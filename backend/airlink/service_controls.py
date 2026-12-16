"""Owner-only controls for the fixed AirLink application services."""
from typing import Literal
import uuid
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, ConfigDict, Field, StrictBool
from .db import get_db
from .security import owner

router = APIRouter(prefix='/api/system/services', tags=['AirLink services'])


class RestartRequest(BaseModel):
    model_config = ConfigDict(extra='forbid')
    target: Literal['monitor', 'api', 'alerts', 'all']
    confirm: StrictBool
    request_id: str = Field(default_factory=lambda: uuid.uuid4().hex, pattern=r'^[a-f0-9]{32}$')


@router.get('')
def status(request_id: str = Query(default=None, pattern=r'^[a-f0-9]{32}$'), user=Depends(owner)):
    from .api import broker
    return broker('services.status', {'request_id': request_id} if request_id else {})


@router.post('/restart', status_code=202)
def restart(data: RestartRequest, user=Depends(owner), db=Depends(get_db)):
    from .api import broker, commit, limited
    if not data.confirm:
        raise HTTPException(422, 'Confirm the service restart first')
    limited('service-restart:' + user.id, 10)
    result = broker('services.restart', data.model_dump())
    commit(db, user, 'system.services.restart_requested', data.target)
    return result
