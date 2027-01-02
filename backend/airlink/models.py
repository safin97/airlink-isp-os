import uuid
from datetime import datetime, timezone
from sqlalchemy import Column, String, Integer, BigInteger, Float, Boolean, DateTime, ForeignKey, ForeignKeyConstraint, JSON, Text, LargeBinary, UniqueConstraint, CheckConstraint, Index
from .db import Base


def now():
    return datetime.now(timezone.utc)


def uid():
    return str(uuid.uuid4())


class Role(Base):
    __tablename__ = "roles"
    name = Column(String(16), primary_key=True)


class User(Base):
    __tablename__ = "users"
    id = Column(String(36), primary_key=True, default=uid)
    username = Column(String(64), nullable=False, unique=True)
    password_hash = Column(Text, nullable=False)
    role = Column(String(16), ForeignKey("roles.name"), nullable=False)
    active = Column(Boolean, default=True, nullable=False)
    created_at = Column(DateTime(timezone=True), default=now, nullable=False)


class ClientPortalSettings(Base):
    __tablename__ = 'client_portal_settings'
    id = Column(Integer, primary_key=True)
    owner_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    sas4_username = Column(String(128), nullable=False)
    enabled = Column(Boolean, nullable=False, default=False)
    subscriber_networks = Column(JSON, nullable=False, default=list)
    version = Column(String(36), nullable=False, default=uid)
    __table_args__ = (CheckConstraint('id = 1'),)


class ClientPortalSession(Base):
    __tablename__ = 'client_portal_sessions'
    digest = Column(String(64), primary_key=True)
    owner_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    config_version = Column(String(36), nullable=False)
    customer_id = Column(Integer, nullable=False)
    username = Column(String(128), nullable=False)
    source_ip = Column(String(64))
    encrypted_token = Column(Text)
    expires_at = Column(DateTime(timezone=True), nullable=False, index=True)


class TelegramAccount(Base):
    __tablename__ = 'telegram_accounts'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    encrypted_state = Column(Text, nullable=False)
    retry_at = Column(DateTime(timezone=True), nullable=True)


class WhatsAppSettings(Base):
    __tablename__ = 'whatsapp_settings'
    id = Column(Integer, primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    sas4_username = Column(String(128), nullable=False)
    encrypted_token = Column(Text, nullable=False)
    config = Column(JSON, nullable=False)
    version = Column(String(36), nullable=False, default=uid)
    verified_at = Column(DateTime(timezone=True))
    retry_at = Column(DateTime(timezone=True))
    last_error = Column(String(300))
    __table_args__ = (CheckConstraint('id = 1'),)


class WhatsAppCustomer(Base):
    __tablename__ = 'whatsapp_customers'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    customer_id = Column(Integer, primary_key=True)
    customer_username = Column(String(128), nullable=False)
    phone_hash = Column(String(64), nullable=False)
    enabled = Column(Boolean, nullable=False, default=False)
    version = Column(String(36), nullable=False, default=uid)
    consent_at = Column(DateTime(timezone=True))
    next_check = Column(DateTime(timezone=True), nullable=False, default=now, index=True)
    last_checked = Column(DateTime(timezone=True))
    last_error = Column(String(300))


class WhatsAppEvent(Base):
    __tablename__ = 'whatsapp_events'
    id = Column(String(64), primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    actor_id = Column(String(36), ForeignKey('users.id', ondelete='SET NULL'))
    customer_id = Column(Integer, nullable=False, index=True)
    version = Column(String(36), nullable=False)
    customer_version = Column(String(36), nullable=False)
    kind = Column(String(20), nullable=False)
    encrypted_payload = Column(Text, nullable=False)
    status = Column(String(16), nullable=False, default='pending', index=True)
    detail = Column(String(300))
    attempts = Column(Integer, nullable=False, default=0)
    next_attempt = Column(DateTime(timezone=True), nullable=False, default=now)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    accepted_at = Column(DateTime(timezone=True))
    message_id = Column(String(256))


class TwilioWhatsAppSettings(Base):
    __tablename__ = 'twilio_whatsapp_settings'
    id = Column(Integer, primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    sas4_username = Column(String(128), nullable=False)
    encrypted_token = Column(Text, nullable=False)
    config = Column(JSON, nullable=False)
    version = Column(String(36), nullable=False, default=uid)
    verified_at = Column(DateTime(timezone=True))
    retry_at = Column(DateTime(timezone=True))
    last_error = Column(String(300))
    __table_args__ = (CheckConstraint('id = 1'),)


class TwilioWhatsAppCustomer(Base):
    __tablename__ = 'twilio_whatsapp_customers'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    customer_id = Column(Integer, primary_key=True)
    customer_username = Column(String(128), nullable=False)
    phone_hash = Column(String(64), nullable=False)
    enabled = Column(Boolean, nullable=False, default=False)
    version = Column(String(36), nullable=False, default=uid)
    consent_at = Column(DateTime(timezone=True))
    next_check = Column(DateTime(timezone=True), nullable=False, default=now, index=True)
    last_checked = Column(DateTime(timezone=True))
    last_error = Column(String(300))


class TwilioWhatsAppEvent(Base):
    __tablename__ = 'twilio_whatsapp_events'
    id = Column(String(64), primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    actor_id = Column(String(36), ForeignKey('users.id', ondelete='SET NULL'))
    customer_id = Column(Integer, nullable=False, index=True)
    version = Column(String(36), nullable=False)
    customer_version = Column(String(36), nullable=False)
    kind = Column(String(20), nullable=False)
    encrypted_payload = Column(Text, nullable=False)
    status = Column(String(16), nullable=False, default='pending', index=True)
    detail = Column(String(300))
    attempts = Column(Integer, nullable=False, default=0)
    next_attempt = Column(DateTime(timezone=True), nullable=False, default=now)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    accepted_at = Column(DateTime(timezone=True))
    message_id = Column(String(256))


class RechargeTelegramSettings(Base):
    __tablename__ = 'recharge_telegram_settings'
    id = Column(Integer, primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    enabled = Column(Boolean, nullable=False, default=False)
    version = Column(String(36), nullable=False, default=uid)
    sender_id = Column(String(30), nullable=False)
    sas4_username = Column(String(128), nullable=False)
    language = Column(String(8), nullable=False, default='en')
    timezone = Column(String(64), nullable=False, default='Asia/Baghdad')
    __table_args__ = (CheckConstraint('id = 1'),)


class TelegramExpirySchedule(Base):
    __tablename__ = 'telegram_expiry_schedule'
    id = Column(Integer, primary_key=True)
    enabled = Column(Boolean, nullable=False, default=False)
    page = Column(Integer, nullable=False, default=1)
    next_check = Column(DateTime(timezone=True), nullable=False, default=now)
    last_checked = Column(DateTime(timezone=True))
    last_error = Column(String(300))
    __table_args__ = (CheckConstraint('id = 1'),)


class RechargeTelegramTemplate(Base):
    __tablename__ = 'recharge_telegram_templates'
    language = Column(String(8), primary_key=True)
    kind = Column(String(20), primary_key=True)
    text = Column(Text, nullable=False)


class RechargeTelegramEvent(Base):
    __tablename__ = 'recharge_telegram_events'
    id = Column(String(64), primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    actor_id = Column(String(36), ForeignKey('users.id', ondelete='SET NULL'))
    customer_id = Column(Integer, nullable=False, index=True)
    version = Column(String(36), nullable=False)
    kind = Column(String(20), nullable=False)
    encrypted_payload = Column(Text, nullable=False)
    status = Column(String(16), nullable=False, default='pending')
    detail = Column(String(300))
    attempts = Column(Integer, nullable=False, default=0)
    next_attempt = Column(DateTime(timezone=True), nullable=False, default=now)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    sent_at = Column(DateTime(timezone=True))


class ManagerParent(Base):
    __tablename__ = "manager_parents"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    parent_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    __table_args__ = (CheckConstraint("user_id != parent_id", name="manager_parent_not_self"),)


class SNMPVisibilityDefault(Base):
    __tablename__ = 'snmp_visibility_default'
    id = Column(Integer, primary_key=True)
    enabled = Column(Boolean, nullable=False)
    __table_args__ = (CheckConstraint('id = 1'),)


class UserSNMPVisibility(Base):
    __tablename__ = 'user_snmp_visibility'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    enabled = Column(Boolean, nullable=False)


class DeviceLoginProfile(Base):
    __tablename__ = 'device_login_profiles'
    id = Column(String(36), primary_key=True, default=uid)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False, index=True)
    name = Column(String(80), nullable=False)
    encrypted_config = Column(Text, nullable=False)
    __table_args__ = (UniqueConstraint('user_id', 'name'),)


class DeviceLoginProfileAccess(Base):
    __tablename__ = 'device_login_profile_access'
    profile_id = Column(String(36), ForeignKey('device_login_profiles.id', ondelete='CASCADE'), primary_key=True)
    manager_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True, index=True)


class UserSectionAccess(Base):
    __tablename__ = "user_section_access"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    sections = Column(JSON, nullable=False)


class UserSectionEdits(Base):
    __tablename__ = "user_section_edits"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    sections = Column(JSON, nullable=False)


class UserSectionDeletes(Base):
    __tablename__ = "user_section_deletes"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    sections = Column(JSON, nullable=False)


class AccessRole(Base):
    __tablename__ = "access_roles"
    id = Column(String(36), primary_key=True, default=uid)
    name = Column(String(64), nullable=False, unique=True)
    sections = Column(JSON, nullable=False)
    editable_sections = Column(JSON, nullable=False)
    deletable_sections = Column(JSON, nullable=False)


class BuiltinAccessRole(Base):
    __tablename__ = "builtin_access_roles"
    id = Column(String(16), primary_key=True)
    name = Column(String(64), nullable=False)
    sections = Column(JSON, nullable=False)
    editable_sections = Column(JSON, nullable=False)
    deletable_sections = Column(JSON, nullable=False)
    deleted = Column(Boolean, nullable=False, default=False)


class UserAccessRole(Base):
    __tablename__ = "user_access_roles"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    access_role_id = Column(String(36), ForeignKey("access_roles.id", ondelete="RESTRICT"), nullable=False)


class ManagerRole(Base):
    __tablename__ = "manager_roles"
    id = Column(String(36), primary_key=True, default=uid)
    name = Column(String(64), nullable=False, unique=True)
    access_role_id = Column(String(36), ForeignKey("access_roles.id", ondelete="RESTRICT"), nullable=False)


class UserManagerRole(Base):
    __tablename__ = "user_manager_roles"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    role_id = Column(String(36), ForeignKey("manager_roles.id", ondelete="RESTRICT"), nullable=False)


class Initialization(Base):
    __tablename__ = "initialization"
    id = Column(Integer, primary_key=True)
    owner_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    __table_args__ = (CheckConstraint("id = 1"),)


class LoginSession(Base):
    __tablename__ = "login_sessions"
    id = Column(String(36), primary_key=True, default=uid)
    user_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    revoked = Column(Boolean, default=False, nullable=False)


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"
    digest = Column(String(64), primary_key=True)
    session_id = Column(String(36), ForeignKey("login_sessions.id"), nullable=False)
    consumed = Column(Boolean, default=False, nullable=False)


class Tower(Base):
    __tablename__ = "towers"
    id = Column(String(36), primary_key=True, default=uid)
    name = Column(String(120), nullable=False)
    latitude = Column(Float)
    longitude = Column(Float)
    location = Column(String(250), default="")
    management_ip = Column(String(45))
    manager_id = Column(String(36), ForeignKey("users.id"))


class Place(Base):
    __tablename__ = "places"
    id = Column(String(36), primary_key=True, default=uid)
    name = Column(String(120), nullable=False, unique=True)


class TowerPlace(Base):
    __tablename__ = "tower_places"
    tower_id = Column(String(36), ForeignKey("towers.id", ondelete="CASCADE"), primary_key=True)
    place_id = Column(String(36), ForeignKey("places.id", ondelete="RESTRICT"), nullable=False, index=True)


class ManagerPlace(Base):
    __tablename__ = "manager_places"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    place_id = Column(String(36), ForeignKey("places.id", ondelete="CASCADE"), primary_key=True)


class TowerAPISettings(Base):
    __tablename__ = "tower_api_settings"
    tower_id = Column(String(36), ForeignKey("towers.id", ondelete="CASCADE"), primary_key=True)
    encrypted_credentials = Column(Text, nullable=False)


class Sector(Base):
    __tablename__ = "sectors"
    id = Column(String(36), primary_key=True, default=uid)
    tower_id = Column(String(36), ForeignKey("towers.id", ondelete="RESTRICT"), nullable=False, index=True)
    name = Column(String(120), nullable=False)
    ssid = Column(String(120), default="")
    frequency_mhz = Column(Integer)
    channel_width_mhz = Column(Integer)
    model = Column(String(120), default="")
    ip_address = Column(String(45))


class SNMPProfile(Base):
    __tablename__ = "snmp_profiles"
    id = Column(String(36), primary_key=True, default=uid)
    name = Column(String(120), nullable=False)
    encrypted_credentials = Column(Text, nullable=False)


class Device(Base):
    __tablename__ = "devices"
    id = Column(String(36), primary_key=True, default=uid)
    tower_id = Column(String(36), ForeignKey("towers.id", ondelete="RESTRICT"), nullable=False, index=True)
    sector_id = Column(String(36), ForeignKey("sectors.id", ondelete="RESTRICT"))
    name = Column(String(120), nullable=False)
    ip_address = Column(String(45), nullable=False, unique=True)
    vendor = Column(String(30), nullable=False, default="generic")
    model = Column(String(120), default="")
    ethernet_speed_port = Column(String(128))
    snmp_profile_id = Column(String(36), ForeignKey("snmp_profiles.id", ondelete="RESTRICT"))
    poll_interval = Column(Integer, default=60, nullable=False)
    connection_timeout = Column(Integer, default=2, server_default="2", nullable=False)
    retries = Column(Integer, default=2, nullable=False)
    failure_threshold = Column(Integer, default=3, nullable=False)
    cpu_threshold = Column(Float, default=90, nullable=False)
    enabled = Column(Boolean, default=True, nullable=False)
    status = Column(String(16), default="unknown", nullable=False)
    failures = Column(Integer, default=0, nullable=False)
    last_poll = Column(DateTime(timezone=True))
    last_availability_check = Column(DateTime(timezone=True))
    last_success = Column(DateTime(timezone=True))
    down_since = Column(DateTime(timezone=True))


class DeviceAssignment(Base):
    __tablename__ = "device_assignments"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    device_id = Column(String(36), ForeignKey("devices.id", ondelete="CASCADE"), primary_key=True)


class Interface(Base):
    __tablename__ = "interfaces"
    id = Column(String(36), primary_key=True, default=uid)
    device_id = Column(String(36), ForeignKey("devices.id", ondelete="CASCADE"), nullable=False, index=True)
    if_index = Column(Integer, nullable=False)
    name = Column(String(250), nullable=False)
    speed_mbps = Column(Float)
    oper_status = Column(Integer)
    __table_args__ = (UniqueConstraint("device_id", "if_index"),)


class Metric(Base):
    __tablename__ = "metrics"
    id = Column(Integer, primary_key=True, autoincrement=True)
    device_id = Column(String(36), ForeignKey("devices.id", ondelete="CASCADE"), nullable=False)
    collected_at = Column(DateTime(timezone=True), default=now, nullable=False)
    values = Column(JSON, nullable=False)
    __table_args__ = (Index("ix_metrics_device_time", "device_id", "collected_at"),
                     Index("ix_metrics_collected_at", "collected_at"),)


class DeviceTelemetrySnapshot(Base):
    __tablename__ = "device_telemetry_snapshots"
    device_id = Column(String(36), ForeignKey("devices.id", ondelete="CASCADE"), primary_key=True)
    fields = Column(JSON, nullable=False)


class RegistrationUsernameSnapshot(Base):
    __tablename__ = 'registration_username_snapshots'
    device_id = Column(String(36), ForeignKey('devices.id', ondelete='CASCADE'), primary_key=True)
    user_id = Column(String(36), ForeignKey('sas4_user_connections.user_id', ondelete='CASCADE'), primary_key=True)
    connection_key = Column(String(64), nullable=False)
    address = Column(String(64), nullable=False)
    clients = Column(JSON, nullable=False)


class DeviceOutage(Base):
    __tablename__ = "device_outages"
    id = Column(String(36), primary_key=True, default=uid)
    device_id = Column(String(36), ForeignKey("devices.id", ondelete="CASCADE"), nullable=False)
    started_at = Column(DateTime(timezone=True), nullable=False)
    ended_at = Column(DateTime(timezone=True), nullable=False)
    __table_args__ = (UniqueConstraint("device_id", "started_at"),
                     CheckConstraint("ended_at >= started_at"),
                     Index("ix_device_outages_device_end", "device_id", "ended_at"))


class Alert(Base):
    __tablename__ = "alerts"
    id = Column(String(36), primary_key=True, default=uid)
    device_id = Column(String(36), ForeignKey("devices.id", ondelete="CASCADE"), nullable=False, index=True)
    kind = Column(String(40), nullable=False)
    severity = Column(String(16), nullable=False)
    message = Column(String(500), nullable=False)
    opened_at = Column(DateTime(timezone=True), default=now, nullable=False)
    resolved_at = Column(DateTime(timezone=True))
    acknowledged_by = Column(String(36), ForeignKey("users.id"))


class NetworkLink(Base):
    __tablename__ = "network_links"
    id = Column(String(36), primary_key=True, default=uid)
    source_id = Column(String(36), ForeignKey("towers.id", ondelete="CASCADE"), nullable=False)
    target_id = Column(String(36), ForeignKey("towers.id", ondelete="CASCADE"), nullable=False)
    evidence = Column(String(500), nullable=False)
    verified_by = Column(String(36), ForeignKey("users.id"), nullable=False)
    verified_at = Column(DateTime(timezone=True), default=now, nullable=False)
    __table_args__ = (CheckConstraint("source_id <> target_id"), UniqueConstraint("source_id", "target_id"))


class UpdateHistory(Base):
    __tablename__ = "update_history"
    id = Column(String(36), primary_key=True, default=uid)
    version = Column(String(40), nullable=False)
    status = Column(String(30), nullable=False)
    detail = Column(Text, default="")
    created_at = Column(DateTime(timezone=True), default=now, nullable=False)


class AuditLog(Base):
    __tablename__ = "audit_logs"
    id = Column(Integer, primary_key=True, autoincrement=True)
    user_id = Column(String(36), ForeignKey("users.id"))
    action = Column(String(120), nullable=False)
    target = Column(Text)
    created_at = Column(DateTime(timezone=True), default=now, nullable=False)


def audit(db, user, action, target=None):
    db.add(AuditLog(user_id=user.id if user else None, action=action, target=target))


class SAS4Connection(Base):
    __tablename__ = "sas4_connection"
    id = Column(Integer, primary_key=True)
    server_url = Column(String(500), nullable=False)
    username = Column(String(128), nullable=False)
    encrypted_password = Column(Text, nullable=False)
    updated_at = Column(DateTime(timezone=True), default=now, nullable=False)
    __table_args__ = (CheckConstraint("id = 1"),)


class SAS4UserConnection(Base):
    __tablename__ = "sas4_user_connections"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    username = Column(String(128), nullable=False)
    encrypted_password = Column(Text, nullable=False)
    updated_at = Column(DateTime(timezone=True), default=now, nullable=False)


class SAS4SessionTelemetry(Base):
    __tablename__ = 'sas4_session_telemetry'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    connection_scope = Column(String(64), primary_key=True)
    session_key = Column(String(64), primary_key=True)
    readings = Column(JSON, nullable=False)
    collected_at = Column(DateTime(timezone=True), nullable=False)


class CustomerProbeSettings(Base):
    __tablename__ = "customer_probe_settings"
    user_id = Column(String(36), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    encrypted_settings = Column(Text, nullable=False)
    updated_at = Column(DateTime(timezone=True), default=now, nullable=False)


class SavedRechargeCard(Base):
    __tablename__ = 'saved_recharge_cards'
    id = Column(String(36), primary_key=True, default=uid)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False, index=True)
    label = Column(String(120), nullable=False, default='')
    profile_id = Column(Integer, nullable=True)
    price_iqd = Column(String(40), nullable=True)
    encrypted_pin = Column(Text, nullable=False)
    pin_digest = Column(String(64), nullable=False)
    created_at = Column(DateTime(timezone=True), default=now, nullable=False)
    __table_args__ = (UniqueConstraint('user_id', 'pin_digest', name='uq_saved_card_pin'),)


class PaymentGateway(Base):
    __tablename__ = 'payment_gateways'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    provider = Column(String(16), primary_key=True)
    environment = Column(String(16), nullable=False, default='sandbox')
    encrypted_credentials = Column(Text, nullable=False)
    updated_at = Column(DateTime(timezone=True), default=now, nullable=False)


class SharedPaymentGateway(Base):
    __tablename__ = 'shared_payment_gateways'
    provider = Column(String(16), primary_key=True)
    # Keep the selection if an owner is removed; never fall back to another bank.
    user_id = Column(String(36), ForeignKey('users.id', ondelete='SET NULL'), nullable=True)


class PaymentGatewayAccess(Base):
    __tablename__ = 'payment_gateway_access'
    provider = Column(String(16), ForeignKey('shared_payment_gateways.provider', ondelete='CASCADE'), primary_key=True)
    mode = Column(String(16), nullable=False, default='all')
    manager_ids = Column(JSON, nullable=False, default=list)
    __table_args__ = (CheckConstraint("mode IN ('all', 'selected')"),)


class RechargePayment(Base):
    __tablename__ = 'recharge_payments'
    __table_args__ = (UniqueConstraint('provider', 'environment', 'provider_id', name='uq_recharge_provider_payment'),)
    id = Column(String(32), primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='SET NULL'), nullable=True, index=True)
    sas4_user_id = Column(Integer, nullable=False)
    sas4_username = Column(String(128), nullable=False)
    provider = Column(String(16), nullable=False)
    environment = Column(String(16), nullable=False)
    encrypted_credentials = Column(Text, nullable=False)
    status = Column(String(32), nullable=False, index=True)
    amount = Column(String(40), nullable=False)
    currency = Column(String(8), nullable=False)
    provider_id = Column(String(128), nullable=True)
    quote = Column(JSON, nullable=False)
    checkout = Column(JSON, nullable=True)
    detail = Column(String(500), nullable=True)
    created_at = Column(DateTime(timezone=True), default=now, nullable=False)
    updated_at = Column(DateTime(timezone=True), default=now, nullable=False)


class RechargeCardReservation(Base):
    __tablename__ = 'recharge_card_reservations'
    card_id = Column(String(36), ForeignKey('saved_recharge_cards.id', ondelete='RESTRICT'), primary_key=True)
    payment_id = Column(String(32), ForeignKey('recharge_payments.id', ondelete='RESTRICT'), nullable=False, unique=True)


class RadiusCardReservation(Base):
    __tablename__ = 'radius_card_reservations'
    source_key = Column(String(64), primary_key=True)
    payment_id = Column(String(32), ForeignKey('recharge_payments.id', ondelete='RESTRICT'), nullable=False, unique=True)
    series = Column(String(128), nullable=False)
    remote_card_id = Column(Integer, nullable=False)
    encrypted_pin = Column(Text, nullable=False)


class SharedPinReservation(Base):
    __tablename__ = 'shared_pin_reservations'
    pin_digest = Column(String(64), primary_key=True)
    payment_id = Column(String(32), ForeignKey('recharge_payments.id', ondelete='RESTRICT'), nullable=False, unique=True)


class TelegramSettings(Base):
    __tablename__ = 'telegram_settings'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False, unique=True)
    id = Column(Integer, primary_key=True)
    enabled = Column(Boolean, nullable=False, default=False)
    encrypted_token = Column(Text, nullable=False)
    chat_id = Column(String(128), nullable=False)
    last_error = Column(String(300))
    last_sent_at = Column(DateTime(timezone=True))


class TelegramNotification(Base):
    __tablename__ = 'telegram_notifications'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    device_id = Column(String(36), ForeignKey('devices.id', ondelete='CASCADE'))
    id = Column(String(36), primary_key=True, default=uid)
    event_key = Column(String(80), nullable=False, unique=True)
    message = Column(Text, nullable=False)
    attempts = Column(Integer, nullable=False, default=0)
    next_attempt = Column(DateTime(timezone=True), nullable=False, default=now)
    sent_at = Column(DateTime(timezone=True))


class TelegramMessageTemplates(Base):
    __tablename__ = 'telegram_message_templates'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    language = Column(String(8), nullable=False, default='en', server_default='en')
    down_message = Column(Text, nullable=False)
    recovery_message = Column(Text, nullable=False)


class CustomerTelegramBot(Base):
    __tablename__ = 'customer_telegram_bots'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    bot_id = Column(String(30), nullable=False, unique=True)
    username = Column(String(128), nullable=False)
    encrypted_token = Column(Text, nullable=False)
    sas4_username = Column(String(128), nullable=False)
    enabled = Column(Boolean, nullable=False, default=False)
    timezone = Column(String(64), nullable=False, default='Asia/Baghdad')
    offset = Column(Integer, nullable=False, default=0)
    poll_at = Column(DateTime(timezone=True), nullable=False, default=now)
    last_error = Column(String(300))


class CustomerTelegramSender(Base):
    __tablename__ = 'customer_telegram_sender'
    __table_args__ = (CheckConstraint('id = 1', name='customer_telegram_single_sender'),)
    id = Column(Integer, primary_key=True)
    user_id = Column(String(36), ForeignKey('customer_telegram_bots.user_id', ondelete='CASCADE'), nullable=False)


class CustomerTelegramLink(Base):
    __tablename__ = 'customer_telegram_links'
    user_id = Column(String(36), ForeignKey('customer_telegram_bots.user_id', ondelete='CASCADE'), primary_key=True)
    customer_id = Column(Integer, primary_key=True)
    customer_username = Column(String(128), nullable=False)
    version = Column(String(36), nullable=False, default=uid)
    language = Column(String(8), nullable=False, default='en')
    chat_id = Column(String(30))
    pending_chat_id = Column(String(30))
    phone_hash = Column(String(64))
    phone_verified_at = Column(DateTime(timezone=True))
    token_hash = Column(String(64), unique=True)
    token_expires = Column(DateTime(timezone=True))
    next_check = Column(DateTime(timezone=True), nullable=False, default=now)
    last_sent_at = Column(DateTime(timezone=True))
    last_error = Column(String(300))


class CustomerTelegramEvent(Base):
    __tablename__ = 'customer_telegram_events'
    id = Column(String(64), primary_key=True)
    user_id = Column(String(36), ForeignKey('customer_telegram_bots.user_id', ondelete='CASCADE'), nullable=False, index=True)
    customer_id = Column(Integer, nullable=False)
    version = Column(String(36), nullable=False)
    kind = Column(String(20), nullable=False)
    expiration = Column(String(80))
    status = Column(String(16), nullable=False, default='pending')
    attempts = Column(Integer, nullable=False, default=0)
    next_attempt = Column(DateTime(timezone=True), nullable=False, default=now)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    sent_at = Column(DateTime(timezone=True))


class DeyeConnection(Base):
    __tablename__ = 'deye_connections'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    region = Column(String(8), nullable=False)
    encrypted_credentials = Column(Text, nullable=False)
    encrypted_token = Column(Text, nullable=False)
    token_expires = Column(DateTime(timezone=True), nullable=False)
    cache = Column(JSON, nullable=False, default=dict)
    dashboard_station = Column(JSON, nullable=True)


class DeyeShare(Base):
    __tablename__ = 'deye_shares'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    owner_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False, index=True)


class DeyeGridHistory(Base):
    __tablename__ = 'deye_grid_history'
    user_id = Column(String(36), ForeignKey('deye_connections.user_id', ondelete='CASCADE'), primary_key=True)
    station_id = Column(String(20), primary_key=True)
    history = Column(JSON, nullable=False, default=dict)


class DeyeGridPeriod(Base):
    __tablename__ = 'deye_grid_periods'
    id = Column(String(36), primary_key=True, default=uid)
    user_id = Column(String(36), nullable=False)
    station_id = Column(String(20), nullable=False)
    state = Column(String(8), nullable=False)
    started_at = Column(DateTime(timezone=True), nullable=False)
    ended_at = Column(DateTime(timezone=True))
    last_seen_at = Column(DateTime(timezone=True), nullable=False)
    confirmed_seconds = Column(Float, nullable=False, default=0)
    __table_args__ = (
        ForeignKeyConstraint(['user_id', 'station_id'],
                             ['deye_grid_history.user_id', 'deye_grid_history.station_id'], ondelete='CASCADE'),
        CheckConstraint("state IN ('up', 'down', 'unknown')", name='ck_deye_grid_period_state'),
        Index('ix_deye_grid_period_station_time', 'user_id', 'station_id', 'started_at', 'id'),
    )


class TTLockConnection(Base):
    __tablename__ = 'ttlock_connections'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    region = Column(String(8), nullable=False)
    encrypted_credentials = Column(Text, nullable=False)
    encrypted_token = Column(Text, nullable=False)
    token_expires = Column(DateTime(timezone=True), nullable=False)


class TTLockCommand(Base):
    __tablename__ = 'ttlock_commands'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    request_id = Column(String(32), primary_key=True)
    lock_id = Column(BigInteger, nullable=False)
    action = Column(String(8), nullable=False)
    status = Column(String(20), nullable=False)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class TTLockApplication(Base):
    __tablename__ = 'ttlock_applications'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    region = Column(String(8), nullable=False)
    encrypted_credentials = Column(Text, nullable=False)


class TTLockMobileOperation(Base):
    __tablename__ = 'ttlock_mobile_operations'
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    request_id = Column(String(32), primary_key=True)
    lock_id = Column(BigInteger, nullable=True)
    action = Column(String(24), nullable=False)
    status = Column(String(24), nullable=False)
    encrypted_payload = Column(Text, nullable=False)
    encrypted_result = Column(Text, nullable=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class TTLockBridge(Base):
    __tablename__ = 'ttlock_bridges'
    id = Column(String(32), primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False, index=True)
    name = Column(String(80), nullable=False)
    token_hash = Column(String(64), nullable=False)
    encrypted_binding = Column(Text, nullable=False)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    active_job_id = Column(String(32), nullable=True)


class TTLockBridgeJob(Base):
    __tablename__ = 'ttlock_bridge_jobs'
    id = Column(String(32), primary_key=True)
    user_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False, index=True)
    bridge_id = Column(String(32), ForeignKey('ttlock_bridges.id'), nullable=False)
    status = Column(String(16), nullable=False)
    encrypted_payload = Column(Text, nullable=False)
    encrypted_result = Column(Text, nullable=True)
    claim_hash = Column(String(64), nullable=True)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class TradingAccount(Base):
    """The owner's single MT5 account, reached through a Windows bridge. Secrets are encrypted."""
    __tablename__ = 'trading_account'
    id = Column(Integer, primary_key=True)
    bridge_url = Column(String(255), nullable=False)
    bridge_fingerprint = Column(String(64), nullable=False)
    encrypted_bridge_key = Column(Text, nullable=False)
    mt5_login = Column(BigInteger, nullable=False)
    mt5_server = Column(String(128), nullable=False)
    encrypted_mt5_password = Column(Text, nullable=False)
    allow_real = Column(Boolean, nullable=False, default=False)
    bot_enabled = Column(Boolean, nullable=False, default=False)
    config = Column(JSON, nullable=False)
    state = Column(JSON, nullable=False)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosDriver(Base):
    """A ZOS taxi driver. Location is the last GPS point the driver app sent."""
    __tablename__ = 'zos_driver'
    id = Column(String(36), primary_key=True, default=uid)
    name = Column(String(80), nullable=False)
    phone = Column(String(24), nullable=False, unique=True)
    email = Column(String(254), nullable=True, unique=True)  # Gmail, when the driver signed up with one
    car = Column(String(80), nullable=False)
    plate = Column(String(24), nullable=False)
    vehicle_model_id = Column(String(120), nullable=True, index=True)
    vehicle_color = Column(String(7), nullable=True)
    vehicle_color_name = Column(String(32), nullable=True)
    vehicle_snapshot = Column(JSON, nullable=True)
    status = Column(String(12), nullable=False, default='pending')  # pending, active, refused, stopped
    password_hash = Column(Text, nullable=False)
    must_change_password = Column(Boolean, nullable=False, default=False)
    on_duty = Column(Boolean, nullable=False, default=False)
    lat = Column(Float, nullable=True)
    lng = Column(Float, nullable=True)
    heading = Column(Float, nullable=True)
    speed = Column(Float, nullable=True)
    located_at = Column(DateTime(timezone=True), nullable=True)
    # What the owner lets this driver do: customer_phone, refuse.
    permissions = Column(JSON, nullable=False, default=lambda: ['customer_phone', 'refuse'])
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosCustomer(Base):
    """A customer. Signs in with phone or Gmail address + password, or with the Gmail button.
    Without a phone, the phone is asked once after the first sign-in."""
    __tablename__ = 'zos_customer'
    id = Column(String(36), primary_key=True, default=uid)
    name = Column(String(80), nullable=False)
    phone = Column(String(24), nullable=True, unique=True)
    password_hash = Column(Text, nullable=True)
    email = Column(String(254), nullable=True, unique=True)
    google_sub = Column(String(255), nullable=True, unique=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosStaff(Base):
    """A ZOS login: office staff or a driver assigned to one bus. Separate from AirLink accounts."""
    __tablename__ = 'zos_staff'
    id = Column(String(36), primary_key=True, default=uid)
    username = Column(String(32), nullable=False, unique=True)
    name = Column(String(80), nullable=False)
    password_hash = Column(Text, nullable=False)
    role = Column(String(10), nullable=False)  # owner, manager, viewer, bus_driver
    bus_id = Column(String(36), ForeignKey('zos_bus.id', name='fk_zos_staff_bus_id', ondelete='SET NULL'), nullable=True)
    permissions = Column(JSON, nullable=False, default=list)
    status = Column(String(10), nullable=False, default='active')  # active, stopped
    must_change_password = Column(Boolean, nullable=False, default=False)
    phone = Column(String(20), nullable=False, default='', server_default='')
    phone_verification_required = Column(Boolean, nullable=False, default=False, server_default='0')
    phone_verified_at = Column(DateTime(timezone=True), nullable=True)
    last_login_at = Column(DateTime(timezone=True), nullable=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosEmailCode(Base):
    """A customer or driver Gmail sign-up waiting for the code sent to that Gmail."""
    __tablename__ = 'zos_email_code'
    kind = Column(String(10), primary_key=True)  # customer, driver
    email = Column(String(254), primary_key=True)
    name = Column(String(80), nullable=False)
    password_hash = Column(Text, nullable=False)
    extra = Column(JSON, nullable=True)  # a driver's phone, car and plate
    code_digest = Column(String(64), nullable=False)
    tries = Column(Integer, nullable=False, default=0)
    sent_at = Column(DateTime(timezone=True), nullable=False, default=now)
    expires_at = Column(DateTime(timezone=True), nullable=False)


class KssWhatsAppSignup(Base):
    __tablename__ = 'kss_whatsapp_signup'
    phone = Column(String(20), primary_key=True)
    challenge_digest = Column(String(64), nullable=False, unique=True)
    name = Column(String(80), nullable=False)
    password_hash = Column(Text, nullable=False)
    verification_sid = Column(String(34), nullable=True)
    channel = Column(String(16), nullable=False, default='whatsapp', server_default='whatsapp')
    config_version = Column(Integer, nullable=False)
    state = Column(String(12), nullable=False)
    tries = Column(Integer, nullable=False, default=0)
    expires_at = Column(DateTime(timezone=True), nullable=False)


class KssManagerPhoneChallenge(Base):
    __tablename__ = 'kss_manager_phone_challenge'
    staff_id = Column(String(36), ForeignKey('zos_staff.id', ondelete='CASCADE'), primary_key=True)
    phone = Column(String(20), nullable=False)
    session_digest = Column(String(64), nullable=False)
    challenge_digest = Column(String(64), nullable=False, unique=True)
    verification_sid = Column(String(34), nullable=True)
    channel = Column(String(16), nullable=False)
    config_version = Column(Integer, nullable=False)
    state = Column(String(12), nullable=False)
    tries = Column(Integer, nullable=False, default=0)
    expires_at = Column(DateTime(timezone=True), nullable=False)


class ZosSetting(Base):
    __tablename__ = 'zos_setting'
    key = Column(String(40), primary_key=True)
    value = Column(Text, nullable=True)


class ZosSession(Base):
    """Sign-in of ZOS staff, a driver or a customer. Only a hash of the token is kept."""
    __tablename__ = 'zos_session'
    digest = Column(String(64), primary_key=True)
    kind = Column(String(10), nullable=False)  # staff, driver, customer
    subject_id = Column(String(36), nullable=False, index=True)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosPrice(Base):
    __tablename__ = 'zos_price'
    id = Column(Integer, primary_key=True)
    start_price = Column(Integer, nullable=False)
    per_km = Column(Integer, nullable=False)
    minimum = Column(Integer, nullable=False)
    currency = Column(String(8), nullable=False)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosBusLine(Base):
    """A bus line: stations in order. Buses go from the first to the final station, then come back."""
    __tablename__ = 'zos_bus_line'
    id = Column(Integer, primary_key=True)
    name = Column(String(80), nullable=False, unique=True)
    fare = Column(Integer, nullable=True)  # per passenger, either direction; None means not set
    fare_currency = Column(String(8), nullable=False, default='IQD', server_default='IQD')
    stations = Column(JSON, nullable=False, default=list)  # [{name, lat, lng}], first to final
    return_stations = Column(JSON, nullable=True)  # None keeps the legacy reverse-going route.
    # The road path from the road service, as [[lat, lng], ...]; None draws straight lines.
    road_going = Column(JSON, nullable=True)
    road_back = Column(JSON, nullable=True)
    status = Column(String(10), nullable=False, default='active')  # active, stopped
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosBus(Base):
    """A bus. It works on one line only, going and coming back."""
    __tablename__ = 'zos_bus'
    id = Column(String(36), primary_key=True, default=uid)
    number = Column(String(24), nullable=False, unique=True)
    plate = Column(String(24), nullable=False)
    driver_name = Column(String(80), nullable=True)
    driver_phone = Column(String(24), nullable=True)
    line_id = Column(Integer, ForeignKey('zos_bus_line.id', ondelete='SET NULL'), nullable=True, index=True)
    status = Column(String(10), nullable=False, default='active')  # active, stopped
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    # The bus GPS link: the bus driver's phone sends the bus position with it.
    gps_digest = Column(String(64), nullable=True, unique=True)
    gps_key = Column(Text, nullable=True)  # the link key, encrypted, so the office can show it again
    lat = Column(Float, nullable=True)
    lng = Column(Float, nullable=True)
    heading = Column(Float, nullable=True)
    direction = Column(String(8), nullable=False, default='going')  # going (to the final station) or back
    located_at = Column(DateTime(timezone=True), nullable=True)


class ZosOrder(Base):
    __tablename__ = 'zos_order'
    id = Column(Integer, primary_key=True)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='SET NULL'), nullable=True, index=True)
    customer_name = Column(String(80), nullable=False)
    customer_phone = Column(String(24), nullable=False)
    pickup_name = Column(String(120), nullable=False)
    pickup_lat = Column(Float, nullable=False)
    pickup_lng = Column(Float, nullable=False)
    destination_name = Column(String(120), nullable=False)
    destination_lat = Column(Float, nullable=False)
    destination_lng = Column(Float, nullable=False)
    road_route = Column(JSON, nullable=True)  # chosen road path, distance, duration and preference
    km = Column(Float, nullable=False)
    price = Column(Integer, nullable=False)
    currency = Column(String(8), nullable=False)
    # new -> sent (to a driver) -> accepted -> picked_up -> done; or cancelled
    status = Column(String(12), nullable=False, default='new', index=True)
    driver_id = Column(String(36), ForeignKey('zos_driver.id', ondelete='SET NULL'), nullable=True, index=True)
    refused_by = Column(JSON, nullable=False, default=list)
    rating = Column(Integer, nullable=True)  # 1 to 5 stars from the customer after the trip.
    rating_comment = Column(String(300), nullable=True)
    rated_at = Column(DateTime(timezone=True), nullable=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosAdvertisement(Base):
    __tablename__ = 'zos_advertisement'
    id = Column(String(36), primary_key=True, default=uid)
    content = Column(JSON, nullable=False)
    enabled = Column(Boolean, nullable=False, default=False)
    claims_verified = Column(Boolean, nullable=False, default=False)
    verification_note = Column(Text, nullable=False, default='')
    starts_at = Column(DateTime(timezone=True), nullable=True)
    expires_at = Column(DateTime(timezone=True), nullable=True)
    version = Column(Integer, nullable=False, default=1)
    updated_by = Column(String(36), ForeignKey('zos_staff.id', ondelete='SET NULL'), nullable=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosAirLinkPackage(Base):
    """A monthly AirLink internet package card on the public AirLink Company page."""
    __tablename__ = 'zos_airlink_package'
    id = Column(String(36), primary_key=True, default=uid)
    content = Column(JSON, nullable=False)  # name, description, benefits, colour, icon, featured badge
    price_iqd = Column(Integer, nullable=False)
    enabled = Column(Boolean, nullable=False, default=False)
    sort = Column(Integer, nullable=False, default=0)
    version = Column(Integer, nullable=False, default=1)
    updated_by = Column(String(36), ForeignKey('zos_staff.id', ondelete='SET NULL'), nullable=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosVehicleModel(Base):
    """A taxi vehicle model (make, model, year, trim, colours, 3D files) as JSON."""
    __tablename__ = 'zos_vehicle_model'
    id = Column(String(120), primary_key=True)
    content = Column(JSON, nullable=False)
    version = Column(Integer, nullable=False, default=1)


class ZosVehicleAsset(Base):
    """One uploaded, checked vehicle asset (3D model or icon) and its files' details."""
    __tablename__ = 'zos_vehicle_asset'
    id = Column(String(36), primary_key=True)
    content = Column(JSON, nullable=False)


class ZosVehicleFile(Base):
    __tablename__ = 'zos_vehicle_file'
    asset_id = Column(String(36), ForeignKey('zos_vehicle_asset.id', ondelete='CASCADE'), primary_key=True)
    name = Column(String(200), primary_key=True)
    mime = Column(String(80), nullable=False)
    data = Column(LargeBinary, nullable=False)


class KssFlightOrder(Base):
    """A flight a KSS customer found on Google Flights and asked the office to buy.
    The owner sets the price, the customer pays with FIB, then the owner buys the ticket."""
    __tablename__ = 'kss_flight_order'
    __table_args__ = (Index('ix_kss_flight_order_status', 'status'),
                      Index('ix_kss_flight_order_customer', 'customer_id'))
    id = Column(String(36), primary_key=True, default=uid)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='SET NULL'), nullable=True)
    status = Column(String(24), nullable=False)
    trip = Column(JSON, nullable=False)  # from, to, dates, passengers, class
    flight = Column(JSON, nullable=False)  # what the customer chose on Google Flights
    passengers = Column(Text, nullable=False)  # encrypted: names, birth dates, passports
    contact = Column(JSON, nullable=False)
    cost_iqd = Column(Integer, nullable=True)  # what the ticket costs the company
    markup_percent = Column(String(12), nullable=True)
    amount = Column(String(40), nullable=True)  # IQD the customer pays
    currency = Column(String(8), nullable=False, default='IQD')
    price_valid_until = Column(DateTime(timezone=True), nullable=True)
    office_note = Column(Text, nullable=True)  # the office's words to the customer
    booking_reference = Column(String(20), nullable=True)
    provider = Column(String(16), nullable=False, default='fib')
    environment = Column(String(16), nullable=True)
    encrypted_credentials = Column(Text, nullable=True)
    provider_id = Column(String(128), nullable=True)
    checkout = Column(JSON, nullable=True)
    detail = Column(Text, nullable=True)
    payment_started_at = Column(DateTime(timezone=True), nullable=True)
    paid_at = Column(DateTime(timezone=True), nullable=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)



class KssOrder(Base):
    """A KSS customer's basket of items from one app, for the people who run those items.
    The owner, the app's managers, or the managers of these items accept it or not."""
    __tablename__ = 'kss_order'
    __table_args__ = (Index('ix_kss_order_app', 'app_id'), Index('ix_kss_order_customer', 'customer_id'))
    id = Column(String(36), primary_key=True, default=uid)
    app_id = Column(String(40), nullable=False)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='SET NULL'), nullable=True)
    status = Column(String(16), nullable=False)  # new, accepted, refused, done, cancelled
    lines = Column(JSON, nullable=False)  # item id, name, price and how many, as when ordered
    total_iqd = Column(Integer, nullable=True)  # null when an item has no price
    managers = Column(JSON, nullable=False)  # managers of these items when ordered; empty: the app's
    contact = Column(JSON, nullable=False)  # name, phone, address
    note = Column(Text, nullable=True)  # the customer's words
    customer_seen = Column(Integer, nullable=False, default=0)  # messages the customer has read
    office_seen = Column(Integer, nullable=False, default=0)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)


class KssOrderMessage(Base):
    __tablename__ = 'kss_order_message'
    __table_args__ = (Index('ix_kss_order_message_order', 'order_id'),)
    id = Column(String(36), primary_key=True, default=uid)
    order_id = Column(String(36), ForeignKey('kss_order.id', ondelete='CASCADE'), nullable=False)
    sender = Column(String(10), nullable=False)  # customer or office
    staff_id = Column(String(36), ForeignKey('zos_staff.id', ondelete='SET NULL'), nullable=True)
    text = Column(Text, nullable=False)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class ZosAdvertisementAsset(Base):
    __tablename__ = 'zos_advertisement_asset'
    id = Column(String(36), primary_key=True, default=uid)
    data = Column(LargeBinary, nullable=False)
    mime = Column(String(32), nullable=False)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class KssCustomerProfile(Base):
    __tablename__ = 'kss_customer_profile'
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='CASCADE'), primary_key=True)
    preferences = Column(JSON, nullable=False, default=dict)
    disabled = Column(Boolean, nullable=False, default=False)
    avatar = Column(Text, nullable=True)  # validated, size-limited image; private to the account
    version = Column(Integer, nullable=False, default=0)
    notifications_seen = Column(DateTime(timezone=True), nullable=True)


class KssNotification(Base):
    __tablename__ = 'kss_notification'
    id = Column(String(36), primary_key=True, default=uid)
    content = Column(JSON, nullable=False)
    app_id = Column(String(31), nullable=False, default='')
    enabled = Column(Boolean, nullable=False, default=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now, index=True)


class KssAppVisit(Base):
    __tablename__ = 'kss_app_visit'
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='CASCADE'), primary_key=True)
    app_id = Column(String(31), primary_key=True)
    count = Column(Integer, nullable=False, default=1)
    last_at = Column(DateTime(timezone=True), nullable=False, default=now, index=True)


class KssAudit(Base):
    __tablename__ = 'kss_audit'
    id = Column(String(36), primary_key=True, default=uid)
    actor_id = Column(String(36), nullable=False)
    actor_kind = Column(String(12), nullable=False)
    action = Column(String(60), nullable=False)
    subject = Column(String(80), nullable=False, default='')
    detail = Column(JSON, nullable=False, default=dict)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now, index=True)


class KssWalletAccount(Base):
    __tablename__ = 'kss_wallet_account'
    __table_args__ = (CheckConstraint('system OR balance_iqd >= 0', name='ck_kss_wallet_nonnegative'),)
    id = Column(String(36), primary_key=True)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='RESTRICT'), nullable=True, unique=True)
    system = Column(Boolean, nullable=False, default=False)
    balance_iqd = Column(BigInteger, nullable=False, default=0)
    version = Column(Integer, nullable=False, default=0)


class KssWalletTransaction(Base):
    __tablename__ = 'kss_wallet_transaction'
    __table_args__ = (UniqueConstraint('customer_id', 'idempotency_key', name='uq_kss_wallet_request'),)
    id = Column(String(36), primary_key=True, default=uid)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='RESTRICT'), nullable=False)
    idempotency_key = Column(String(64), nullable=False)
    kind = Column(String(16), nullable=False)
    amount_iqd = Column(BigInteger, nullable=False)
    target = Column(String(80), nullable=False)
    order_reference = Column(String(80), nullable=True, unique=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now, index=True)


class KssWalletPosting(Base):
    __tablename__ = 'kss_wallet_posting'
    transaction_id = Column(String(36), ForeignKey('kss_wallet_transaction.id', ondelete='RESTRICT'), primary_key=True)
    account_id = Column(String(36), ForeignKey('kss_wallet_account.id', ondelete='RESTRICT'), primary_key=True)
    delta_iqd = Column(BigInteger, nullable=False)
    balance_iqd = Column(BigInteger, nullable=False)


class KssWalletFunding(Base):
    __tablename__ = 'kss_wallet_funding'
    __table_args__ = (UniqueConstraint('customer_id', 'idempotency_key', name='uq_kss_funding_request'),)
    id = Column(String(36), primary_key=True, default=uid)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='RESTRICT'), nullable=False, index=True)
    idempotency_key = Column(String(64), nullable=False)
    amount_iqd = Column(BigInteger, nullable=False)
    status = Column(String(24), nullable=False, default='creating')
    environment = Column(String(16), nullable=False)
    encrypted_credentials = Column(Text, nullable=False)
    provider_id = Column(String(128), nullable=True, unique=True)
    checkout = Column(JSON, nullable=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)


class KssWalletWithdrawal(Base):
    __tablename__ = 'kss_wallet_withdrawal'
    __table_args__ = (UniqueConstraint('customer_id', 'idempotency_key', name='uq_kss_withdrawal_request'),
                     CheckConstraint('amount_iqd > 0', name='ck_kss_withdrawal_amount'),)
    id = Column(String(36), primary_key=True, default=uid)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='RESTRICT'), nullable=False, index=True)
    idempotency_key = Column(String(64), nullable=False)
    amount_iqd = Column(BigInteger, nullable=False)
    status = Column(String(16), nullable=False, default='pending')
    expires_at = Column(DateTime(timezone=True), nullable=False)
    transaction_id = Column(String(36), ForeignKey('kss_wallet_transaction.id', ondelete='RESTRICT'), nullable=True, unique=True)
    staff_id = Column(String(36), ForeignKey('zos_staff.id', ondelete='RESTRICT'), nullable=True)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    completed_at = Column(DateTime(timezone=True), nullable=True)


class KssPaymentRequest(Base):
    __tablename__ = 'kss_payment_request'
    id = Column(String(36), primary_key=True, default=uid)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='RESTRICT'), nullable=False)
    amount_iqd = Column(BigInteger, nullable=False)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    transaction_id = Column(String(36), ForeignKey('kss_wallet_transaction.id', ondelete='RESTRICT'), nullable=True, unique=True)


class KssServiceResource(Base):
    """Owner supplied inventory; never a fabricated external availability feed."""
    __tablename__ = 'kss_service_resource'
    id = Column(String(36), primary_key=True, default=uid)
    app_id = Column(String(31), nullable=False, index=True)
    kind = Column(String(16), nullable=False)
    data = Column(JSON, nullable=False)
    active = Column(Boolean, nullable=False, default=True)
    version = Column(Integer, nullable=False, default=0)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class KssServiceBooking(Base):
    __tablename__ = 'kss_service_booking'
    id = Column(String(36), primary_key=True, default=uid)
    app_id = Column(String(31), nullable=False, index=True)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='RESTRICT'), nullable=False, index=True)
    resource_id = Column(String(36), ForeignKey('kss_service_resource.id', ondelete='RESTRICT'), nullable=True, index=True)
    kind = Column(String(16), nullable=False)
    status = Column(String(24), nullable=False, default='confirmed')
    data = Column(JSON, nullable=False)
    total_iqd = Column(BigInteger, nullable=False, default=0)
    units = Column(Integer, nullable=False, default=1)
    start_date = Column(String(10), nullable=True)
    end_date = Column(String(10), nullable=True)
    idempotency_key = Column(String(64), nullable=False)
    version = Column(Integer, nullable=False, default=0)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)
    updated_at = Column(DateTime(timezone=True), nullable=False, default=now)
    __table_args__ = (UniqueConstraint('customer_id', 'idempotency_key', name='uq_kss_booking_request'),
                     CheckConstraint('total_iqd >= 0 AND units > 0', name='ck_kss_booking_amount'),)


class KssPrivateDocument(Base):
    __tablename__ = 'kss_private_document'
    id = Column(String(36), primary_key=True, default=uid)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='CASCADE'), nullable=False, index=True)
    app_id = Column(String(31), nullable=False)
    purpose = Column(String(16), nullable=False)
    mime = Column(String(40), nullable=False)
    name = Column(String(100), nullable=False)
    content = Column(LargeBinary, nullable=False)  # existing application Fernet key
    status = Column(String(12), nullable=False, default='pending')
    reviewer_id = Column(String(36), nullable=True)
    expires_at = Column(DateTime(timezone=True), nullable=True)
    item_ids = Column(JSON, nullable=False, default=list)
    quantities = Column(JSON, nullable=False, default=dict)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class KssServiceProfile(Base):
    __tablename__ = 'kss_service_profile'
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='CASCADE'), primary_key=True)
    app_id = Column(String(31), primary_key=True)
    data = Column(JSON, nullable=False, default=dict)


class KssServiceReview(Base):
    __tablename__ = 'kss_service_review'
    id = Column(String(36), primary_key=True, default=uid)
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='RESTRICT'), nullable=False)
    app_id = Column(String(31), nullable=False, index=True)
    reference = Column(String(80), nullable=False, unique=True)
    target = Column(String(36), nullable=False)
    rating = Column(Integer, nullable=False)
    text = Column(String(1000), nullable=False)
    created_at = Column(DateTime(timezone=True), nullable=False, default=now)


class KssTaxiTrip(Base):
    __tablename__ = 'kss_taxi_trip'
    order_id = Column(Integer, ForeignKey('zos_order.id', ondelete='CASCADE'), primary_key=True)
    category = Column(String(12), nullable=False, default='standard')
    scheduled_at = Column(DateTime(timezone=True), nullable=True)
    payment = Column(String(8), nullable=False, default='cash')
    automatic = Column(Boolean, nullable=False, default=True)
    messages = Column(JSON, nullable=False, default=list)
    version = Column(Integer, nullable=False, default=0)
    share_digest = Column(String(64), nullable=True, unique=True)
    share_expires = Column(DateTime(timezone=True), nullable=True)


class KssDriverPhoto(Base):
    __tablename__ = 'kss_driver_photo'
    driver_id = Column(String(36), ForeignKey('zos_driver.id', ondelete='CASCADE'), primary_key=True)
    avatar = Column(Text, nullable=True)


class KssInternetLink(Base):
    """One verified subscription per KSS customer; subscribers may be shared by customers."""
    __tablename__ = 'kss_internet_link'
    customer_id = Column(String(36), ForeignKey('zos_customer.id', ondelete='CASCADE'), primary_key=True)
    owner_id = Column(String(36), ForeignKey('users.id', ondelete='CASCADE'), nullable=False)
    subscriber_id = Column(Integer, nullable=False)
    username = Column(String(128), nullable=False)
    config_version = Column(String(36), nullable=False)
    encrypted_token = Column(Text, nullable=False)
    verified_at = Column(DateTime(timezone=True), nullable=False, default=now)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    __table_args__ = (Index('ix_kss_internet_subscriber', 'owner_id', 'subscriber_id'),)
