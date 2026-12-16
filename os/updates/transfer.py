"""Bounded, resumable HTTPS ranges for signed application packages."""
import json
import os
import shutil
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed

CHUNK_SIZE = 8 * 1024 * 1024
WORKERS = 4


def discard_parts(destination):
    shutil.rmtree(destination.with_suffix('.parts'), ignore_errors=True)


def download_parts(meta, destination, opener_factory, progress):
    """Return False for servers without ranges; callers still verify all bytes."""
    folder = destination.with_suffix('.parts')
    identity = {key: meta[key] for key in ('url', 'size', 'sha256')}
    # One range per connection avoids repeatedly negotiating GitHub/CDN TLS.
    chunk_size = max(CHUNK_SIZE, (meta['size'] + WORKERS - 1) // WORKERS)
    identity['chunk_size'] = chunk_size
    try:
        cached = json.loads((folder / 'identity.json').read_text())
    except (OSError, ValueError):
        cached = None
    if cached != identity:
        discard_parts(destination)
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    (folder / 'identity.json').write_text(json.dumps(identity))
    ranges = [(start, min(start + chunk_size, meta['size']) - 1)
              for start in range(0, meta['size'], chunk_size)]
    received = {}
    pending = []
    for index, (start, end) in enumerate(ranges):
        part = folder / str(index)
        if part.is_file() and part.stat().st_size == end - start + 1:
            received[index] = end - start + 1
        else:
            part.unlink(missing_ok=True)
            pending.append(index)
    progress(sum(received.values()), meta['size'])
    lock, stop, unsupported = threading.Lock(), threading.Event(), threading.Event()
    last_progress = time.monotonic()

    def fetch(index):
        nonlocal last_progress
        if stop.is_set():
            return
        start, end = ranges[index]
        request = urllib.request.Request(meta['url'], headers={
            'Range': f'bytes={start}-{end}', 'Accept-Encoding': 'identity'})
        partial = folder / f'{index}.partial'
        try:
            with opener_factory().open(request, timeout=30) as source:
                if (source.status != 206 or
                        source.headers.get('Content-Range') != f'bytes {start}-{end}/{meta["size"]}' or
                        source.headers.get('Content-Encoding', 'identity') != 'identity'):
                    unsupported.set()
                    stop.set()
                    return
                total = 0
                with partial.open('wb') as output:
                    while not stop.is_set():
                        block = source.read(min(256 * 1024, end - start + 2 - total))
                        if not block:
                            break
                        total += len(block)
                        if total > end - start + 1:
                            raise ValueError('Download range exceeds signed size')
                        output.write(block)
                        with lock:
                            received[index] = total
                            if time.monotonic() - last_progress >= .5:
                                progress(sum(received.values()), meta['size'])
                                last_progress = time.monotonic()
                    if stop.is_set():
                        return
                    if total != end - start + 1:
                        raise ValueError('Incomplete download range; retry to resume')
                    output.flush()
                    os.fsync(output.fileno())
                partial.replace(folder / str(index))
        except urllib.error.HTTPError as exc:
            if exc.code in (400, 405, 416, 501):
                exc.close()
                unsupported.set()
                stop.set()
                return
            raise
        finally:
            partial.unlink(missing_ok=True)

    failure = None
    with ThreadPoolExecutor(max_workers=WORKERS, thread_name_prefix='update-range') as pool:
        futures = [pool.submit(fetch, index) for index in pending]
        for future in as_completed(futures):
            try:
                future.result()
            except Exception as exc:
                failure = failure or exc
                stop.set()
    if unsupported.is_set():
        discard_parts(destination)
        return False
    if failure:
        raise failure
    temp = destination.with_suffix('.partial')
    try:
        with temp.open('wb') as output:
            for index in range(len(ranges)):
                with (folder / str(index)).open('rb') as source:
                    shutil.copyfileobj(source, output, 1024 * 1024)
            output.flush()
            os.fsync(output.fileno())
        temp.replace(destination)
    finally:
        temp.unlink(missing_ok=True)
    progress(meta['size'], meta['size'])
    return True
