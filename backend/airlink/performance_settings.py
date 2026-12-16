"""Owner-only controls for analytics resource budgets."""
from typing import Literal
from fastapi import APIRouter, Depends
from pydantic import BaseModel, ConfigDict, Field
from .db import get_db
from .security import owner

router = APIRouter(prefix='/api/system/performance', tags=['Performance settings'])


class PerformanceSettings(BaseModel):
    model_config = ConfigDict(extra='forbid', strict=True)
    backend: Literal['auto', 'cpu', 'cuda']
    gpu_memory_mib: int = Field(ge=64, le=4096)
    cpu_percent: int = Field(ge=25, le=102400)
    ram_mib: int = Field(ge=512, le=65536)
    interval_seconds: int = Field(ge=5, le=60)


@router.get('')
def status(user=Depends(owner)):
    from .api import broker, cache
    from .analytics_cache import status as analytics_status
    return {**broker('performance.status'), 'analytics': analytics_status(cache)}


@router.put('')
def apply(data: PerformanceSettings, user=Depends(owner), db=Depends(get_db)):
    from .api import broker, commit, limited
    limited('performance-settings:' + user.id, 10)
    result = broker('performance.apply', data.model_dump())
    commit(db, user, 'system.performance.updated', 'analytics')
    return result
