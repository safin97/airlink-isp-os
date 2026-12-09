import os
from dataclasses import dataclass, field


@dataclass(frozen=True)
class Settings:
    database_url: str = os.getenv("DATABASE_URL", "postgresql+psycopg://airlink@/airlink")
    redis_url: str = os.getenv("REDIS_URL", "redis://127.0.0.1:6379/0")
    secret: str = os.getenv("AIRLINK_JWT_SECRET", "")
    encryption_key: str = os.getenv("AIRLINK_ENCRYPTION_KEY", "")
    bootstrap_token: str = os.getenv("AIRLINK_BOOTSTRAP_TOKEN", "")
    secure_cookies: bool = os.getenv("AIRLINK_SECURE_COOKIES", "true") == "true"
    client_http_enabled: bool = os.getenv("AIRLINK_CLIENT_HTTP_ENABLED", "false") == "true"
    dashboard_http_enabled: bool = os.getenv("AIRLINK_DASHBOARD_HTTP_ENABLED", "false") == "true"
    testing: bool = os.getenv("AIRLINK_TESTING", "false") == "true"
    broker_socket: str = os.getenv("AIRLINK_BROKER_SOCKET", "/run/airlink/control.sock")
    access_seconds: int = 900
    client_phone_password: str = field(default_factory=lambda: os.getenv("AIRLINK_CLIENT_PHONE_PASSWORD", ""), repr=False)
    client_phone_only: bool = os.getenv("AIRLINK_CLIENT_PHONE_ONLY", "false") == "true"
    fib_card_manager_id: int = int(os.getenv("AIRLINK_FIB_CARD_MANAGER_ID", "0"))
    fib_card_manager_name: str = os.getenv("AIRLINK_FIB_CARD_MANAGER_NAME", "")
    fib_shared_stock: bool = os.getenv("AIRLINK_FIB_SHARED_STOCK", "false") == "true"

    def validate(self):
        if self.fib_card_manager_id < 0:
            raise RuntimeError("AIRLINK_FIB_CARD_MANAGER_ID must be zero or a positive manager ID")
        if len(self.secret) < 48:
            raise RuntimeError("AIRLINK_JWT_SECRET must have at least 48 random characters")
        from cryptography.fernet import Fernet
        Fernet(self.encryption_key.encode())


settings = Settings()
