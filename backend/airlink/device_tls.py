"""Certificate pinning for airOS devices, which ship self-signed certificates.

The first connection records the device certificate before any credentials are
sent. Every later connection in the same login must present that certificate.
This is trust on first use: it stops a certificate changing during a login, but
cannot prove the identity of a device that was already impersonated.
"""
import hashlib
import ssl


def certificate_rejected(error):
    """True only for an untrusted certificate, never for other network failures."""
    while error is not None:
        if isinstance(error, ssl.SSLCertVerificationError) or 'CERTIFICATE_VERIFY_FAILED' in str(error):
            return True
        error = error.__cause__ or error.__context__
    return False


def pinned_context():
    pinned = {}

    def check(connection):
        certificate = connection.getpeercert(True)
        if not certificate:
            raise ssl.SSLError('Device did not present a certificate')
        fingerprint = hashlib.sha256(certificate).hexdigest()
        if pinned.setdefault('sha256', fingerprint) != fingerprint:
            raise ssl.SSLError('Device certificate changed during login')

    # httpx's sync client uses blocking sockets and async clients use memory
    # objects; both must run the check.
    class PinnedSocket(ssl.SSLSocket):
        def do_handshake(self, *args, **kwargs):
            super().do_handshake(*args, **kwargs)
            check(self)

    class PinnedObject(ssl.SSLObject):
        def do_handshake(self):
            super().do_handshake()
            check(self)

    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    try:
        # airOS certificates may use 1024-bit keys, refused by Debian's default level.
        context.set_ciphers('DEFAULT:@SECLEVEL=1')
    except ssl.SSLError:
        pass  # LibreSSL has no security levels.
    context.sslsocket_class = PinnedSocket
    context.sslobject_class = PinnedObject
    return context
