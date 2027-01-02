import importlib.util
import json
from pathlib import Path
from datetime import timedelta
import pytest
import httpx
from sqlalchemy import select, inspect
from alembic.migration import MigrationContext
from alembic.operations import Operations
from airlink import kss_whatsapp as wa
from airlink.db import SessionLocal, engine
from airlink.models import KssWhatsAppSignup, ZosCustomer, ZosSetting, now
from test_zos import boss, office_account

MANAGE='/api/zos/kss/whatsapp/manage'
START='/api/zos/customer/whatsapp/start'
CONFIRM='/api/zos/customer/whatsapp/confirm'
ACCOUNT='AC'+'a'*32
SERVICE='VA'+'b'*32
SID='VE'+'c'*32
TOKEN='fixture-token-not-real'
PHONE='+9647501234567'
INPUT={'name':'Test customer','phone':'07501234567','password':'customer-password-42','consent':True,'language':'ku'}


@pytest.fixture
def provider(monkeypatch):
    calls=[]
    channel='whatsapp'
    def cloud(cfg, method, suffix='', body=None):
        nonlocal channel
        calls.append((method,suffix,body))
        if method=='GET':
            return {'sid':SERVICE,'account_sid':ACCOUNT,'whatsapp':{'msg_service_sid':'MG'+'d'*32}}
        if suffix=='/Verifications':
            channel=body['Channel']
        return {'status':'approved' if suffix=='/VerificationCheck' and body['Code']=='123456' else 'pending',
                'sid':SID,'to':PHONE,'channel':channel,'service_sid':SERVICE,'account_sid':ACCOUNT}
    monkeypatch.setattr(wa,'cloud',cloud)
    return calls


def enable(client,boss):
    saved=client.put(MANAGE,headers=boss,json={'account_sid':ACCOUNT,'service_sid':SERVICE,'auth_token':TOKEN,'version':0})
    assert saved.status_code==200,saved.text
    checked=client.post('/api/zos/kss/whatsapp/check',headers=boss)
    assert checked.status_code==200,checked.text
    data=checked.json()
    response=client.put(MANAGE,headers=boss,json={k:v for k,v in {**data,'enabled':True}.items() if k not in ('checked','whatsapp_checked','token_saved')})
    assert response.status_code==200,response.text
    return response.json()


def test_owner_setup_secret_storage_and_no_test_messages(client,boss,provider):
    _,manager=office_account(client,boss,'manager','whatsapp-manager')
    assert client.get(MANAGE).status_code==401
    assert client.get(MANAGE,headers=manager).status_code==403
    assert client.get('/api/zos/customer/config').json()['whatsapp_signup'] is False
    assert client.post(START,json=INPUT).status_code==503
    data=enable(client,boss)
    assert data['token_saved'] and data['checked'] and data['enabled']
    assert provider==[('GET','',None)]
    assert TOKEN not in client.get(MANAGE,headers=boss).text
    assert ACCOUNT not in client.get('/api/zos/customer/config').text
    with SessionLocal() as db:
        saved=db.get(ZosSetting,wa.CONFIG).value
        assert TOKEN not in saved and 'encrypted_token' in saved
    body={k:v for k,v in data.items() if k not in ('checked','whatsapp_checked','token_saved')}
    bad=client.put(MANAGE,headers=boss,json={**body,'auth_token':'changed-token'})
    assert bad.status_code==409
    assert 'changed-token' not in bad.text
    assert client.put(MANAGE,headers=manager,json=body).status_code==403


def test_signup_requires_provider_approval_and_consumes_challenge_once(client,boss,provider):
    enable(client,boss)
    assert client.post('/api/zos/customer/signup',json={k:v for k,v in INPUT.items() if k in ('name','phone','password')}).status_code==409
    started=client.post(START,json=INPUT)
    assert started.status_code==202,started.text
    challenge=started.json()['challenge']
    assert started.json()['phone']==PHONE
    assert provider[-1][2]=={'To':PHONE,'Channel':'whatsapp','Locale':'en'}
    with SessionLocal() as db:
        row=db.get(KssWhatsAppSignup,PHONE)
        assert row.challenge_digest!=challenge and row.password_hash!=INPUT['password']
        assert db.scalar(select(ZosCustomer)) is None
    wrong=client.post(CONFIRM,json={'challenge':challenge,'code':'000000'})
    assert wrong.status_code==400
    accepted=client.post(CONFIRM,json={'challenge':challenge,'code':'123456'})
    assert accepted.status_code==201,accepted.text
    assert accepted.json()['customer']['phone']==PHONE
    assert client.post(CONFIRM,json={'challenge':challenge,'code':'123456'}).status_code==410
    for number in ('07501234567','9647501234567',PHONE):
        assert client.post('/api/zos/customer/login',json={'phone':number,'password':INPUT['password']}).status_code==200
    assert client.post(START,json=INPUT).status_code==409


def test_consent_resend_limit_expiry_and_wrong_code_limit(client,boss,provider):
    enable(client,boss)
    assert client.post(START,json={**INPUT,'consent':False}).status_code==422
    assert client.post(START,json={**INPUT,'phone':'1234'}).status_code==422
    started=client.post(START,json=INPUT).json()
    count=len(provider)
    assert client.post(START,json=INPUT).status_code==429
    assert len(provider)==count
    for _ in range(5):
        assert client.post(CONFIRM,json={'challenge':started['challenge'],'code':'999999'}).status_code==400
    assert client.post(CONFIRM,json={'challenge':started['challenge'],'code':'123456'}).status_code==410
    with SessionLocal() as db:
        row=db.get(KssWhatsAppSignup,PHONE);row.tries=0;row.expires_at=now()-timedelta(seconds=1);db.commit()
    assert client.post(CONFIRM,json={'challenge':started['challenge'],'code':'123456'}).status_code==410
    with SessionLocal() as db:
        assert db.scalar(select(ZosCustomer)) is None


def test_wrong_binding_pending_claim_and_changed_settings_never_create_account(client,boss,provider,monkeypatch):
    data=enable(client,boss)
    challenge=client.post(START,json=INPUT).json()['challenge']
    with SessionLocal() as db:
        row=db.get(KssWhatsAppSignup,PHONE);row.state='checking';db.commit()
    before=len(provider)
    assert client.post(CONFIRM,json={'challenge':challenge,'code':'123456'}).status_code==409
    assert len(provider)==before
    with SessionLocal() as db:
        row=db.get(KssWhatsAppSignup,PHONE);row.state='pending';db.commit()
    monkeypatch.setattr(wa,'cloud',lambda *args,**kwargs:{'status':'approved','sid':SID,'to':'+15550000000','channel':'whatsapp','service_sid':SERVICE,'account_sid':ACCOUNT})
    assert client.post(CONFIRM,json={'challenge':challenge,'code':'123456'}).status_code==503
    body={k:v for k,v in {**data,'enabled':False}.items() if k not in ('checked','whatsapp_checked','token_saved')}
    assert client.put(MANAGE,headers=boss,json=body).status_code==200
    assert client.post(CONFIRM,json={'challenge':challenge,'code':'123456'}).status_code==503
    with SessionLocal() as db:
        assert db.scalar(select(ZosCustomer)) is None


def test_provider_transport_is_fixed_authenticated_and_errors_are_redacted(monkeypatch):
    from airlink.security import cipher
    cfg={'account_sid':ACCOUNT,'service_sid':SERVICE,'encrypted_token':cipher().encrypt(TOKEN.encode()).decode()}
    calls=[]
    class Client:
        def __init__(self,**kwargs):
            assert kwargs['follow_redirects'] is False and kwargs['trust_env'] is False
        def __enter__(self):return self
        def __exit__(self,*_):pass
        def request(self,method,url,**kwargs):
            assert url=='https://verify.twilio.com/v2/Services/'+SERVICE+'/Verifications'
            assert kwargs['auth']==(ACCOUNT,TOKEN)
            calls.append(kwargs['data'])
            return httpx.Response(401,json={'message':TOKEN,'account_sid':ACCOUNT})
    monkeypatch.setattr(wa.httpx,'Client',Client)
    with pytest.raises(wa.HTTPException) as error:
        wa.cloud(cfg,'POST','/Verifications',{'To':PHONE,'Channel':'whatsapp'})
    assert error.value.status_code==503 and TOKEN not in error.value.detail
    assert len(calls)==1


def test_resend_replaces_challenge_and_daily_quota_is_persistent(client,boss,provider,monkeypatch):
    data=enable(client,boss)
    first=client.post(START,json=INPUT).json()['challenge']
    stamp=wa.time.time()
    monkeypatch.setattr(wa.time,'time',lambda:stamp+61)
    second=client.post(START,json=INPUT)
    assert second.status_code==202
    assert second.json()['challenge']!=first
    assert client.post(CONFIRM,json={'challenge':first,'code':'123456'}).status_code==410
    with SessionLocal() as db:
        gate=json.loads(db.get(ZosSetting,wa.GATE).value)
        assert gate['count']==2 and gate['phones'][wa.digest(PHONE)]['count']==2
        cfg=db.get(ZosSetting,wa.CONFIG);value=json.loads(cfg.value);value['daily_limit']=2;cfg.value=json.dumps(value);db.commit()
    count=len(provider)
    assert client.post(START,json={**INPUT,'phone':'+9647501111111'}).status_code==429
    assert len(provider)==count


def test_existing_local_phone_is_not_registered_again(client,boss,provider):
    with SessionLocal() as db:
        db.add(ZosCustomer(name='Existing',phone='07501234567'));db.commit()
    enable(client,boss)
    assert client.post(START,json={**INPUT,'phone':PHONE}).status_code==409
    assert provider==[('GET','',None)]


def test_signup_migration_preserves_customers(client):
    with SessionLocal() as db:
        db.add(ZosCustomer(id='existing',name='Existing',phone=PHONE));db.commit()
    path=Path(__file__).resolve().parents[1]/'database/versions/b1d3e5f7a9c2_kss_whatsapp_signup.py'
    spec=importlib.util.spec_from_file_location('whatsapp_signup_migration',path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    with engine.begin() as connection:
        module.op=Operations(MigrationContext.configure(connection))
        module.downgrade();module.upgrade()
        assert {c['name'] for c in inspect(connection).get_columns('kss_whatsapp_signup')}==set(KssWhatsAppSignup.__table__.columns.keys())-{'channel'}
    with SessionLocal() as db:
        assert db.get(ZosCustomer,'existing').phone==PHONE


def enable_sms(client, boss, data):
    body={k:v for k,v in data.items() if k not in ('checked','whatsapp_checked','token_saved')}
    response=client.put(MANAGE,headers=boss,json={**body,'sms_enabled':True})
    assert response.status_code==200,response.text
    return response.json()


def test_sms_requires_enabled_channel_and_approved_code(client,boss,provider):
    data=enable(client,boss)
    sms={**INPUT,'channel':'sms'}
    assert client.post('/api/zos/customer/phone/start',json=sms).status_code==503
    assert len(provider)==1
    assert client.post('/api/zos/customer/phone/start',json={**INPUT,'channel':'call'}).status_code==422
    enabled=enable_sms(client,boss,data)
    config=client.get('/api/zos/customer/config').json()
    assert config['sms_signup'] and config['whatsapp_signup']
    # Older owner screens must not accidentally switch SMS off.
    old={k:v for k,v in enabled.items() if k not in ('checked','whatsapp_checked','token_saved','sms_enabled')}
    assert client.put(MANAGE,headers=boss,json=old).json()['sms_enabled'] is True
    response=client.post('/api/zos/customer/phone/start',json=sms)
    assert response.status_code==202,response.text
    assert response.json()['channel']=='sms'
    assert provider[-1][2]=={'To':PHONE,'Channel':'sms','Locale':'en'}
    challenge=response.json()['challenge']
    with SessionLocal() as db:
        assert db.get(KssWhatsAppSignup,PHONE).channel=='sms'
        assert db.scalar(select(ZosCustomer)) is None
    assert client.post('/api/zos/customer/phone/confirm',json={'challenge':challenge,'code':'000000'}).status_code==400
    accepted=client.post('/api/zos/customer/phone/confirm',json={'challenge':challenge,'code':'123456'})
    assert accepted.status_code==201,accepted.text
    assert accepted.json()['customer']['phone']==PHONE
    assert client.post('/api/zos/customer/phone/confirm',json={'challenge':challenge,'code':'123456'}).status_code==410
    assert client.post('/api/zos/customer/login',json={'phone':'07501234567','password':INPUT['password']}).status_code==200


def test_sms_only_setup_does_not_require_whatsapp_sender(client,boss,provider,monkeypatch):
    original=wa.cloud
    def no_whatsapp(cfg,method,suffix='',body=None):
        if method=='GET':
            return {'sid':SERVICE,'account_sid':ACCOUNT,'whatsapp':{'msg_service_sid':None}}
        return original(cfg,method,suffix,body)
    monkeypatch.setattr(wa,'cloud',no_whatsapp)
    saved=client.put(MANAGE,headers=boss,json={'account_sid':ACCOUNT,'service_sid':SERVICE,'auth_token':TOKEN,'version':0})
    assert saved.status_code==200
    checked=client.post('/api/zos/kss/whatsapp/check',headers=boss).json()
    assert checked['checked'] and not checked['whatsapp_checked']
    data=enable_sms(client,boss,checked)
    assert client.get('/api/zos/customer/config').json()['sms_signup'] is True
    assert client.get('/api/zos/customer/config').json()['whatsapp_signup'] is False
    assert client.post('/api/zos/customer/signup',json={k:v for k,v in INPUT.items() if k in ('name','phone','password')}).status_code==409
    body={k:v for k,v in data.items() if k not in ('checked','whatsapp_checked','token_saved')}
    assert client.put(MANAGE,headers=boss,json={**body,'enabled':True}).status_code==409
    assert client.put(MANAGE,headers=boss,json={**body,'auth_token':'new-token'}).status_code==409
    assert client.post('/api/zos/customer/phone/start',json={**INPUT,'channel':'sms'}).status_code==202


def test_sms_and_whatsapp_share_limits_and_replace_challenges(client,boss,provider,monkeypatch):
    enable_sms(client,boss,enable(client,boss))
    first=client.post(START,json=INPUT).json()['challenge']
    count=len(provider)
    assert client.post('/api/zos/customer/phone/start',json={**INPUT,'channel':'sms'}).status_code==429
    assert len(provider)==count
    stamp=wa.time.time();monkeypatch.setattr(wa.time,'time',lambda:stamp+61)
    second=client.post('/api/zos/customer/phone/start',json={**INPUT,'channel':'sms'})
    assert second.status_code==202
    assert client.post(CONFIRM,json={'challenge':first,'code':'123456'}).status_code==410
    with SessionLocal() as db:
        assert db.get(KssWhatsAppSignup,PHONE).channel=='sms'
        assert json.loads(db.get(ZosSetting,wa.GATE).value)['count']==2
    assert client.post('/api/zos/customer/phone/confirm',json={'challenge':second.json()['challenge'],'code':'123456'}).status_code==201


@pytest.mark.parametrize('mismatch_at',['start','confirm'])
def test_sms_never_accepts_wrong_provider_channel(client,boss,provider,monkeypatch,mismatch_at):
    enable_sms(client,boss,enable(client,boss))
    original=wa.cloud
    def wrong_channel(cfg,method,suffix='',body=None):
        value=original(cfg,method,suffix,body)
        if suffix==('/Verifications' if mismatch_at=='start' else '/VerificationCheck'):
            value['channel']='whatsapp'
        return value
    monkeypatch.setattr(wa,'cloud',wrong_channel)
    started=client.post('/api/zos/customer/phone/start',json={**INPUT,'channel':'sms'})
    if mismatch_at=='start':
        assert started.status_code==503
    else:
        assert started.status_code==202
        assert client.post('/api/zos/customer/phone/confirm',json={'challenge':started.json()['challenge'],'code':'123456'}).status_code==503
    with SessionLocal() as db:
        assert db.scalar(select(ZosCustomer)) is None


def test_sms_migration_preserves_existing_challenges_and_accounts(client):
    with SessionLocal() as db:
        db.add(ZosCustomer(id='existing-sms',name='Existing',phone=PHONE))
        db.add(KssWhatsAppSignup(phone='+9647500000000',challenge_digest='f'*64,name='Pending',password_hash='hash',
                                config_version=4,state='pending',tries=0,expires_at=now()+timedelta(minutes=5)))
        db.commit()
    path=Path(__file__).resolve().parents[1]/'database/versions/c2e4f6a8b0d3_kss_sms_signup.py'
    spec=importlib.util.spec_from_file_location('sms_signup_migration',path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    with engine.begin() as connection:
        module.op=Operations(MigrationContext.configure(connection))
        module.downgrade();module.upgrade()
        assert {c['name'] for c in inspect(connection).get_columns('kss_whatsapp_signup')}==set(KssWhatsAppSignup.__table__.columns.keys())
    with SessionLocal() as db:
        assert db.get(ZosCustomer,'existing-sms').phone==PHONE
        pending=db.get(KssWhatsAppSignup,'+9647500000000')
        assert pending.channel=='whatsapp' and pending.challenge_digest=='f'*64 and pending.config_version==4
