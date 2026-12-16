import hashlib
import io
import threading
from concurrent.futures import ThreadPoolExecutor
from types import SimpleNamespace

import pytest

from updates import transfer, update


@pytest.fixture
def ranges(tmp_path, monkeypatch):
    monkeypatch.setattr(transfer, 'CHUNK_SIZE', 8)
    content = b'0123456789abcdefghijklmnopqrstuv'
    meta = {'version': '0.2.0', 'sequence': 2,
            'url': 'https://example.test/package.deb', 'size': len(content),
            'sha256': hashlib.sha256(content).hexdigest()}
    destination = tmp_path / 'package.deb'
    requests = []

    def opener(request, timeout):
        value = request.get_header('Range')
        start, end = map(int, value.removeprefix('bytes=').split('-'))
        requests.append((start, end))
        source = io.BytesIO(content[start:end + 1])
        source.status = 206
        source.headers = {'Content-Range': f'bytes {start}-{end}/{len(content)}'}
        return source

    return meta, destination, requests, opener, content


def test_parallel_ranges_assemble_exact_bytes_and_bound_concurrency(ranges):
    meta, destination, requests, opener, content = ranges
    barrier = threading.Barrier(4)
    def concurrent(request, timeout):
        response = opener(request, timeout)
        if int(request.get_header('Range').split('=')[1].split('-')[0]) < 32:
            barrier.wait(timeout=3)
        return response
    progress = []
    assert transfer.download_parts(meta, destination, lambda: SimpleNamespace(open=concurrent),
                                   lambda got, total: progress.append((got, total)))
    assert destination.read_bytes() == content
    assert sorted(requests) == [(0, 7), (8, 15), (16, 23), (24, 31)]
    assert progress[-1] == (len(content), len(content))
    assert all(0 <= got <= total for got, total in progress)


def test_retry_reuses_completed_ranges_but_new_release_discards_them(ranges, monkeypatch):
    meta, destination, requests, opener, content = ranges
    monkeypatch.setattr(transfer, 'ThreadPoolExecutor', lambda **kwargs: ThreadPoolExecutor(max_workers=1))
    def disconnected(request, timeout):
        if request.get_header('Range') == 'bytes=8-15':
            raise TimeoutError('Disconnected')
        return opener(request, timeout)
    with pytest.raises(TimeoutError):
        transfer.download_parts(meta, destination, lambda: SimpleNamespace(open=disconnected), lambda *a: None)
    assert not destination.exists()
    assert destination.with_suffix('.parts').joinpath('0').read_bytes() == content[:8]
    requests.clear()
    assert transfer.download_parts(meta, destination, lambda: SimpleNamespace(open=opener), lambda *a: None)
    assert (0, 7) not in requests
    assert destination.read_bytes() == content
    requests.clear()
    assert transfer.download_parts({**meta, 'sha256': 'b' * 64}, destination,
                                   lambda: SimpleNamespace(open=opener), lambda *a: None)
    assert (0, 7) in requests


@pytest.mark.parametrize('kind', ['ignored', 'wrong_range', 'encoded'])
def test_unsupported_ranges_request_sequential_fallback(ranges, kind):
    meta, destination, _, opener, _ = ranges
    def unsupported(request, timeout):
        source = opener(request, timeout)
        if kind == 'ignored':
            source.status = 200
        elif kind == 'wrong_range':
            source.headers['Content-Range'] = 'bytes 0-7/999'
        else:
            source.headers['Content-Encoding'] = 'gzip'
        return source
    assert not transfer.download_parts(meta, destination, lambda: SimpleNamespace(open=unsupported), lambda *a: None)
    assert not destination.exists()
    assert not destination.with_suffix('.parts').exists()


@pytest.mark.parametrize('content', [b'x', b'x' * 9])
def test_truncated_and_oversized_ranges_never_replace_package(ranges, content):
    meta, destination, _, opener, _ = ranges
    destination.write_bytes(b'previous')
    def damaged(request, timeout):
        expected = opener(request, timeout)
        source = io.BytesIO(content)
        source.status, source.headers = expected.status, expected.headers
        return source
    with pytest.raises(ValueError):
        transfer.download_parts(meta, destination, lambda: SimpleNamespace(open=damaged), lambda *a: None)
    assert destination.read_bytes() == b'previous'


def test_package_path_checks_digest_and_discards_bad_cached_ranges(ranges, monkeypatch):
    meta, destination, _, opener, _ = ranges
    monkeypatch.setattr(update, 'ROOT', destination.parent)
    monkeypatch.setattr(update.urllib.request, 'build_opener', lambda *a: SimpleNamespace(open=opener))
    monkeypatch.setattr(update, 'verify_package', lambda *a: (_ for _ in ()).throw(ValueError('Package digest mismatch')))
    with pytest.raises(ValueError, match='digest mismatch'):
        update.download_package(meta)
    assert not destination.with_suffix('.parts').exists()
    assert update.read(destination.parent / 'transfer.json', {})['status'] == 'failed'


def test_package_falls_back_and_still_verifies(ranges, monkeypatch):
    meta, destination, _, _, content = ranges
    monkeypatch.setattr(update, 'ROOT', destination.parent)
    monkeypatch.setattr(transfer, 'download_parts', lambda *a: False)
    def sequential(url, path, limit, progress):
        assert url == meta['url'] and limit == len(content)
        path.write_bytes(content)
    checked = []
    monkeypatch.setattr(update, 'download', sequential)
    monkeypatch.setattr(update, 'verify_package', lambda value: checked.append(value))
    update.download_package(meta)
    assert checked == [meta]
    assert update.read(destination.parent / 'transfer.json', {})['status'] == 'verified'
