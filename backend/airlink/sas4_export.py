"""Account-scoped Excel exports, compatible with AirLink Tools -> Import Data.

No AirLink writes. Only the explicit recovery export may include subscriber passwords.
Jobs and files are short-lived memory objects, never local database backups.
"""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
import io
import re
import secrets
import threading
import time
from types import SimpleNamespace
from xml.sax.saxutils import escape
from zipfile import ZipFile, ZIP_DEFLATED

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict, StrictBool
from . import sas4, section_access
from .db import get_db
from .models import audit, now
from .online_sessions import connection_key

router = APIRouter(prefix='/api/integrations/sas4/client-exports', tags=['AirLink'])
MAX_USERS = 100000
MAX_SECONDS = 1800
FILE_TTL = 900
MAX_BYTES = 32 * 1024 * 1024
COLUMNS = ('username', 'password', 'profile', 'parent', 'expiration', 'firstname',
           'lastname', 'phone', 'email', 'company', 'city', 'address', 'contract_id',
           'national_id', 'static_ip')
MIME = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'


class ExportProblem(Exception):
    """Only deliberately public, credential-free error messages."""


class ExportInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    include_passwords: StrictBool = False


def text_value(value):
    if value is None:
        return ''
    if type(value) not in (str, int, float, bool):
        raise ExportProblem('AirLink returned an unsupported user field. No partial file was exported.')
    value = str(value)
    if re.search(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ud800-\udfff\ufffe\uffff]', value) or len(value.encode('utf-16-le')) // 2 > 32767:
        raise ExportProblem('A user field cannot be stored safely in Excel. No partial file was exported.')
    return value


def list_users(client, headers, checkpoint):
    """Verify every page; never silently export a first page or truncated list."""
    rows, seen, usernames, total, per_page = [], set(), set(), None, None
    for page in range(1, MAX_USERS + 2):
        checkpoint()
        result = sas4.response_json(client.post(sas4.DEFAULT_SERVER + sas4.API_PATH + 'index/user',
            headers=headers, json=sas4.wire_payload({'page': page, 'count': 500,
            'sortBy': 'id', 'direction': 'asc', 'search': ''})))
        batch = result.get('data')
        try:
            count = int(result['total'])
            size = int(result['per_page'])
            current = int(result['current_page'])
            if (count < 0 or count > MAX_USERS or size < 1 or size > 500 or current != page or
                    not isinstance(batch, list) or len(batch) > size or
                    (total is not None and (total != count or per_page != size))):
                raise ValueError()
        except (KeyError, ValueError, TypeError):
            raise ExportProblem('AirLink returned an incomplete or changing user list, or exceeded 100,000 users. Retry the export.') from None
        total, per_page = count, size
        for row in batch:
            if not isinstance(row, dict):
                raise ExportProblem('AirLink returned an invalid user list.')
            uid, username = row.get('id'), row.get('username')
            if (not str(uid).isdigit() or int(uid) < 1 or not isinstance(username, str) or
                    not username or str(uid) in seen or username.casefold() in usernames):
                raise ExportProblem('AirLink returned duplicate or invalid users. Retry the export.')
            seen.add(str(uid))
            usernames.add(username.casefold())
            # Never hold password or unrelated private fields from the list response.
            profile = row.get('profile_details')
            profile_name = profile.get('name') if isinstance(profile, dict) else row.get('profile_name')
            rows.append((int(uid), username, text_value(profile_name), text_value(row.get('parent_username'))))
        if len(rows) == total:
            return rows
        if not batch or len(batch) != size or len(rows) > total:
            raise ExportProblem('The user list changed during export. Retry to include all users.')
    raise ExportProblem('The user list could not be exported completely.')


def export_data(connection, password, include_passwords, progress, transport=None):
    started = time.monotonic()
    processed, total = 0, None

    def checkpoint():
        if time.monotonic() - started > MAX_SECONDS:
            raise ExportProblem('Export exceeded 30 minutes. No partial file was exported. Try again when AirLink responds faster.')
        progress(processed, total)

    rows, statuses, size = [], [], 0
    with sas4.sas4_session(connection, password, transport) as (client, headers):
        # Export is an AirLink operation. Read only what this AirLink login returns;
        # do not require AirLink's separate native-export or permission-list feature.
        users = list_users(client, headers, checkpoint)
        total = len(users)
        for uid, username, listed_profile, listed_parent in users:
            checkpoint()
            record = sas4.raw_user(client, headers, uid)
            if record.get('username') != username:
                raise ExportProblem('A username changed during export. Retry to capture a consistent list.')
            profile = record.get('profile_name')
            if not profile and isinstance(record.get('profile_details'), dict):
                profile = record['profile_details'].get('name')
            values = {key: text_value(record.get(key)) for key in COLUMNS
                      if key not in ('password', 'profile', 'parent')}
            values.update(password='', profile=text_value(profile) or listed_profile,
                          parent=text_value(record.get('parent_username')) or listed_parent)
            if include_passwords:
                # The vendor's user overview is the published password display route.
                result = sas4.response_json(client.get(sas4.DEFAULT_SERVER + sas4.API_PATH + f'user/overview/{uid}', headers=headers))
                overview = result.get('data')
                if (result.get('status') not in (200, '200') or not isinstance(overview, dict) or
                        overview.get('username') != username):
                    raise ExportProblem('AirLink could not supply a user password for recovery. No partial recovery file was exported.')
                secret = overview.get('password')
                if not isinstance(secret, str) or not secret or re.fullmatch(r'[*•●]+', secret):
                    raise ExportProblem('AirLink hid or omitted a user password. Export without passwords, or use a AirLink account that can read the actual passwords.')
                values['password'] = text_value(secret)
                if not values['profile']:
                    values['profile'] = text_value(overview.get('profile_name'))
                if len(username) < 2 or not values['profile']:
                    raise ExportProblem('A user is missing a valid username or service profile for AirLink import. Export without passwords to review the list.')
                try:
                    if values['expiration']:
                        datetime.strptime(values['expiration'], '%Y-%m-%d %H:%M:%S')
                except ValueError:
                    raise ExportProblem('A user expiry date is not in AirLink import format. Export without passwords to review the list.') from None
            row = [values[key] for key in COLUMNS]
            size += sum(len(value.encode('utf-8')) for value in row)
            if size > MAX_BYTES:
                raise ExportProblem('Export exceeded the 32 MiB data limit. No partial file was exported.')
            rows.append(row)
            public = sas4.client_record(record)
            enabled = sas4.flag(record.get('enabled'))
            statuses.append([username, 'Yes' if enabled is True else 'No' if enabled is False else 'Unknown',
                             public['status'], text_value(record.get('last_online'))])
            processed += 1
        checkpoint()
        if list_users(client, headers, checkpoint) != users:
            raise ExportProblem('Users were added, deleted or renamed during export. Retry to capture all users.')
    return workbook(rows, statuses, include_passwords, connection.username)


def worksheet(rows, widths, table=True):
    """Small dependency-free OOXML writer. All fields are literal text, never formulas."""
    out = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
           '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
           '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
           '<cols>']
    for index, width in enumerate(widths, 1):
        out.append(f'<col min="{index}" max="{index}" width="{width}" customWidth="1"/>')
    out.append('</cols><sheetData>')
    count = 0
    for count, row in enumerate(rows, 1):
        out.append(f'<row r="{count}" ht="{28 if count == 1 else 36}" customHeight="1">')
        for index, value in enumerate(row):
            ref = chr(65 + index) + str(count)  # These fixed sheets contain fewer than 26 columns.
            # Escape OOXML's own _xNNNN_ notation so passwords/IDs stay literal
            # in Excel and AirLink's spreadsheet importer as well as XML parsers.
            literal = re.sub(r'_x([0-9a-fA-F]{4})_', r'_x005F_x\1_', text_value(value))
            literal = escape(literal).replace('\r', '&#13;')
            out.append(f'<c r="{ref}" s="{1 if count == 1 else 0}" t="inlineStr"><is><t xml:space="preserve">{literal}</t></is></c>')
        out.append('</row>')
    out.append('</sheetData>')
    if table:
        out.append(f'<autoFilter ref="A1:{chr(64 + len(widths))}{count}"/>')
    out.append('</worksheet>')
    return ''.join(out)


def workbook(rows, statuses, include_passwords, account):
    guide = [
        ['AirLink recovery', 'Instructions'],
        ['Exported at (UTC)', now().isoformat()],
        ['AirLink account', account],
        ['Scope', f'All {len(rows)} users visible to this AirLink account; search and page selection are ignored.'],
        ['Passwords', 'Included. Store this file privately.' if include_passwords else 'NOT INCLUDED. Supply actual passwords before importing; do not import blank passwords.'],
        ['1. Prepare AirLink', 'Create the same service profile names and manager usernames on the destination first.'],
        ['2. Upload', 'Open Tools > Import Data in AirLink, upload this .xlsx file, then choose Users. Only the first sheet is imported.'],
        ['3. Map columns', 'Match each column to its header and select Ignore Header. Do not change usernames, passwords or leading zeros in Excel.'],
        ['4. Existing users', 'Leave Update Existing Records off for missing users only. Enable it only when you intend to overwrite matching accounts, if your AirLink version supports it.'],
        ['5. Import', 'Review AirLink validation errors and correct them before importing. Required permissions: Tools - Import Data and Users - Create.'],
        ['Expiry', 'Dates retain AirLink server time. A blank expiration creates an expired account.'],
        ['Account status', 'Review the Account status sheet. Excel import does not restore disabled state, MAC locks, custom RADIUS settings or site assignments; reapply these before allowing access.'],
        ['Limitations', 'This is a subscriber export, not a full RADIUS backup. Billing, balances, remaining quotas, sessions, profile definitions and manager accounts are not restored. Use AirLink system backups for full recovery.'],
        ['Source', 'https://help.snono-systems.com/books/sas-radius/page/import-data'],
    ]
    sheets = [('Users', worksheet([COLUMNS, *rows], [24, 24, 25, 24, 23, 22, 22, 22, 30, 25, 22, 40, 23, 23, 22])),
              ('Recovery guide', worksheet(guide, [25, 110], False)),
              ('Account status', worksheet([['username', 'enabled', 'status', 'last_online'], *statuses], [26, 16, 28, 24]))]
    output = io.BytesIO()
    with ZipFile(output, 'w', ZIP_DEFLATED) as archive:
        archive.writestr('[Content_Types].xml', '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>' + ''.join(f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for i in range(1, 4)) + '</Types>')
        archive.writestr('_rels/.rels', '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        archive.writestr('xl/workbook.xml', '<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>' + ''.join(f'<sheet name="{name}" sheetId="{i}" r:id="rId{i}"/>' for i, (name, _) in enumerate(sheets, 1)) + '</sheets></workbook>')
        archive.writestr('xl/_rels/workbook.xml.rels', '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' + ''.join(f'<Relationship Id="rId{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i}.xml"/>' for i in range(1, 4)) + '<Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>')
        archive.writestr('xl/styles.xml', '<?xml version="1.0"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF2454A6"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="2"><xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf><xf numFmtId="49" fontId="1" fillId="2" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>')
        for i, (_, content) in enumerate(sheets, 1):
            archive.writestr(f'xl/worksheets/sheet{i}.xml', content)
    return output.getvalue()


class ExportJobs:
    def __init__(self):
        self.lock = threading.RLock()
        self.entries = {}
        self.pool = None

    def forget(self, token):
        with self.lock:
            job = self.entries.pop(token, None)
            if job and job.get('timer'):
                job['timer'].cancel()

    def stop(self):
        with self.lock:
            for token in list(self.entries):
                self.forget(token)
            if self.pool:
                self.pool.shutdown(wait=False, cancel_futures=True)
                self.pool = None

    def start(self, key, connection, password, include_passwords):
        with self.lock:
            for token, job in list(self.entries.items()):
                if job['expires'] <= time.monotonic():
                    self.forget(token)
                elif job['key'][0] == key[0]:
                    if job['status'] == 'working':
                        raise HTTPException(409, 'An export is already running for your account. Wait for it to finish.')
                    self.forget(token)
            if len(self.entries) >= 4:
                raise HTTPException(429, 'Other exports are still available or running. Try again later.')
            token = secrets.token_urlsafe(24)
            timer = threading.Timer(MAX_SECONDS + 60, self.forget, args=(token,))
            timer.daemon = True
            job = {'key': key, 'status': 'working', 'processed': 0, 'total': None,
                   'include_passwords': include_passwords, 'filename': 'airlink-users-' + now().strftime('%Y%m%d-%H%M%S') + '.xlsx',
                   'expires': time.monotonic() + MAX_SECONDS + 60, 'timer': timer}
            self.entries[token] = job
            if self.pool is None:
                self.pool = ThreadPoolExecutor(max_workers=2, thread_name_prefix='sas4-export')
            self.pool.submit(self.run, token, SimpleNamespace(username=connection.username), password, include_passwords)
            timer.start()
            return token

    def run(self, token, connection, password, include_passwords):
        def progress(processed, total):
            with self.lock:
                if token not in self.entries:
                    raise ExportProblem('Export expired or was cancelled.')
                self.entries[token].update(processed=processed, total=total)
        try:
            data = export_data(connection, password, include_passwords, progress)
            result = {'status': 'ready', 'data': data}
        except (ExportProblem, sas4.SAS4Error) as exc:
            result = {'status': 'failed', 'error': str(exc)}
        except Exception:
            result = {'status': 'failed', 'error': 'The export could not finish. No partial file was exported. Retry or check AirLink connectivity.'}
        with self.lock:
            job = self.entries.get(token)
            if job is not None:
                job['timer'].cancel()
                timer = threading.Timer(FILE_TTL, self.forget, args=(token,))
                timer.daemon = True
                job.update(result, expires=time.monotonic() + FILE_TTL, timer=timer)
                timer.start()

    def get(self, token, key):
        with self.lock:
            job = self.entries.get(token)
            if not job or job['key'] != key or job['expires'] <= time.monotonic():
                raise HTTPException(404, 'Export expired or is unavailable. Start a new export.')
            return dict(job)


service = ExportJobs()


def access(user, db):
    section_access.require_any(user, ('isp_card',), db)
    section_access.require_any(user, ('isp_user_export',), db)
    connection, password = sas4.local_user_connection(db, user)
    return connection_key(user, connection), connection, password


@router.post('', status_code=202)
def create_export(data: ExportInput, user=Depends(sas4.sas4_access), db=Depends(get_db)):
    key, connection, password = access(user, db)
    token = service.start(key, connection, password, data.include_passwords)
    audit(db, user, 'sas4.users_export.start', 'with_passwords' if data.include_passwords else 'without_passwords')
    db.commit()
    return {'id': token}


@router.get('/{token}')
def export_status(token: str, user=Depends(sas4.sas4_access), db=Depends(get_db)):
    key, _, _ = access(user, db)
    job = service.get(token, key)
    return {name: job.get(name) for name in ('status', 'processed', 'total', 'include_passwords', 'filename', 'error')}


@router.get('/{token}/file')
def download_export(token: str, user=Depends(sas4.sas4_access), db=Depends(get_db)):
    key, _, _ = access(user, db)
    job = service.get(token, key)
    if job['status'] != 'ready':
        raise HTTPException(409, 'Export is not ready. Check its status first.')
    audit(db, user, 'sas4.users_export.download', f'{job["total"]} users; passwords={job["include_passwords"]}')
    db.commit()
    return Response(job['data'], media_type=MIME,
                    headers={'Content-Disposition': f'attachment; filename="{job["filename"]}"', 'Cache-Control': 'no-store'})


@router.post('/{token}/cancel', status_code=204)
def cancel_export(token: str, user=Depends(sas4.sas4_access), db=Depends(get_db)):
    key, _, _ = access(user, db)
    service.get(token, key)
    service.forget(token)
    return Response(status_code=204)
