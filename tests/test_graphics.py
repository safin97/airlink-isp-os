import signal
import subprocess
from console import graphics
import pytest


@pytest.fixture(autouse=True)
def isolate_gpu_inventory(monkeypatch, tmp_path):
    discover = graphics.nvidia_providers
    monkeypatch.setattr(graphics, 'PCI_ROOT', tmp_path)
    monkeypatch.setattr(graphics, 'nvidia_providers', lambda env: [])
    return discover


def test_nvidia_provider_discovery_uses_display_and_filters_names(monkeypatch, isolate_gpu_inventory):
    def run(command, **kwargs):
        assert command == ['/usr/bin/xrandr', '--listproviders']
        assert kwargs['env']['DISPLAY'] == ':7'
        assert kwargs['timeout'] == 3
        return subprocess.CompletedProcess(command, 0,
            'Provider 0: name:modesetting\nProvider 1: name:NVIDIA-G0\n'
            'Provider 2: name:NVIDIA-G1\nProvider 3: name:NVIDIA-G0\n'
            'Provider 4: name:NVIDIA-G2 unexpected suffix\n', '')
    monkeypatch.setattr(graphics.subprocess, 'run', run)
    assert isolate_gpu_inventory({'DISPLAY': ':7'}) == ['NVIDIA-G0', 'NVIDIA-G1']


@pytest.mark.parametrize('error', [FileNotFoundError(), subprocess.TimeoutExpired('xrandr', 3)])
def test_unavailable_provider_discovery_is_optional(monkeypatch, isolate_gpu_inventory, error):
    def fail(*args, **kwargs):
        raise error
    monkeypatch.setattr(graphics.subprocess, 'run', fail)
    assert isolate_gpu_inventory({'DISPLAY': ':0'}) == []


def test_failed_provider_command_does_not_use_partial_output(monkeypatch, isolate_gpu_inventory):
    monkeypatch.setattr(graphics.subprocess, 'run', lambda *a, **kw:
                        subprocess.CompletedProcess(a, 1, 'Provider 1: name:NVIDIA-G0\n', 'failed'))
    assert isolate_gpu_inventory({'DISPLAY': ':0'}) == []


def test_broken_default_nvidia_uses_second_working_provider(monkeypatch):
    monkeypatch.setattr(graphics, 'nvidia_providers', lambda env: ['NVIDIA-G0', 'NVIDIA-G1'])
    tried = []

    def renderer(env, **kwargs):
        provider = env.get('__NV_PRIME_RENDER_OFFLOAD_PROVIDER')
        tried.append(provider)
        return 'NVIDIA RTX' if provider else None

    monkeypatch.setattr(graphics, 'renderer', renderer)
    monkeypatch.setattr(graphics, 'qt_works', lambda env:
                        env.get('__NV_PRIME_RENDER_OFFLOAD_PROVIDER') == 'NVIDIA-G1')
    result = graphics.select_environment({'DISPLAY': ':0', 'DRI_PRIME': 'stale'})
    assert tried == [None, 'NVIDIA-G0', 'NVIDIA-G1']
    assert result['__NV_PRIME_RENDER_OFFLOAD_PROVIDER'] == 'NVIDIA-G1'
    assert result['QT_WIDGETS_RHI'] == '1'
    assert 'DRI_PRIME' not in result


def test_secondary_mesa_gpu_used_when_default_renderers_fail(monkeypatch, tmp_path):
    for bus, kind, driver in [('0000:01:00.0', '0x030000', 'amdgpu'),
                              ('0000:02:00.0', '0x030200', 'i915'),
                              ('0000:03:00.0', '0x020000', 'amdgpu'),
                              ('0000:04:00.0', '0x030000', 'vfio-pci')]:
        device = tmp_path / bus
        device.mkdir()
        (device / 'class').write_text(kind)
        (device / 'driver').symlink_to(tmp_path / 'drivers' / driver)
    assert graphics.mesa_devices() == ['pci-0000_02_00_0', 'pci-0000_01_00_0']
    monkeypatch.setattr(graphics, 'renderer', lambda env, **kw:
                        'Mesa Intel' if env.get('DRI_PRIME') == 'pci-0000_02_00_0' else None)
    monkeypatch.setattr(graphics, 'qt_works', lambda env: True)
    result = graphics.select_environment({'DISPLAY': ':0'})
    assert result['DRI_PRIME'] == 'pci-0000_02_00_0'
    assert '__GLX_VENDOR_LIBRARY_NAME' not in result
    assert result['AIRLINK_PANEL_RENDERER'] == 'OpenGL compositing — Mesa Intel'
    assert 'DRI_PRIME' not in graphics.raster_environment(result)


def test_prefers_working_nvidia_and_leaves_service_environment_unchanged(monkeypatch):
    source = {'DISPLAY': ':0', 'AIRLINK_TEST': 'preserved'}
    monkeypatch.setattr(graphics, 'renderer', lambda env, **kw: 'NVIDIA GeForce RTX 4090')
    monkeypatch.setattr(graphics, 'qt_works', lambda env: True)
    result = graphics.select_environment(source)
    assert result['__NV_PRIME_RENDER_OFFLOAD'] == '1'
    assert result['QT_WIDGETS_RHI'] == '1'
    assert result['QT_WIDGETS_RHI_BACKEND'] == 'opengl'
    assert result['AIRLINK_PANEL_RENDERER'].endswith('NVIDIA GeForce RTX 4090')
    assert source == {'DISPLAY': ':0', 'AIRLINK_TEST': 'preserved'}


def test_broken_nvidia_qt_context_falls_back_to_working_default_gpu(monkeypatch):
    monkeypatch.setattr(graphics, 'renderer', lambda env, **kw:
                        'NVIDIA RTX' if '__NV_PRIME_RENDER_OFFLOAD' in env else 'Mesa Intel UHD')
    monkeypatch.setattr(graphics, 'qt_works', lambda env: '__NV_PRIME_RENDER_OFFLOAD' not in env)
    result = graphics.select_environment({'DISPLAY': ':0'})
    assert '__GLX_VENDOR_LIBRARY_NAME' not in result
    assert result['AIRLINK_PANEL_RENDERER'].endswith('Mesa Intel UHD')
    assert result['QT_WIDGETS_RHI'] == '1'


@pytest.mark.parametrize('environment', [{}, {'DISPLAY': ':0', 'QT_QPA_PLATFORM': 'offscreen'}])
def test_headless_does_not_probe(monkeypatch, environment):
    monkeypatch.setattr(graphics, 'renderer', lambda env, **kw: pytest.fail('unexpected probe'))
    assert graphics.select_environment(environment)['QT_WIDGETS_RHI'] == '0'


def test_both_probes_fail_raster_clears_all_nvidia_overrides(monkeypatch):
    monkeypatch.setattr(graphics, 'renderer', lambda env, **kw: None)
    source = {key: 'unwanted' for key in graphics.GRAPHICS_KEYS}
    source['DISPLAY'] = ':0'
    result = graphics.select_environment(source)
    assert '__NV_PRIME_RENDER_OFFLOAD' not in result
    assert '__NV_PRIME_RENDER_OFFLOAD_PROVIDER' not in result
    assert 'QT_WIDGETS_RHI_BACKEND' not in result
    assert result['QT_WIDGETS_RHI'] == '0'


@pytest.mark.parametrize('output,expected', [
    ('direct rendering: Yes\nOpenGL renderer string: NVIDIA GeForce RTX 4090/PCIe/SSE2', 'NVIDIA GeForce RTX 4090/PCIe/SSE2'),
    ('direct rendering: Yes\nOpenGL renderer string: Mesa Intel UHD\n    Accelerated: yes', 'Mesa Intel UHD'),
    ('direct rendering: No\nOpenGL renderer string: NVIDIA RTX', None),
    ('direct rendering: Yes\nOpenGL renderer string: llvmpipe (LLVM 19)', None),
    ('direct rendering: Yes\nOpenGL renderer string: softpipe', None),
    ('direct rendering: Yes\nOpenGL renderer string: Mesa\n    Accelerated: no', None),
    ('', None),
])
def test_gl_probe_reports_only_hardware(monkeypatch, output, expected):
    monkeypatch.setattr(graphics.subprocess, 'run', lambda *a, **kw:
                        subprocess.CompletedProcess(a, 0, output, ''))
    assert graphics.renderer({}) == expected


@pytest.mark.parametrize('vendor,expected', [('NVIDIA Corporation', 'Quadro RTX 4000/PCIe/SSE2'),
                                          ('Mesa', None)])
def test_nvidia_selection_uses_vendor_not_product_name(monkeypatch, vendor, expected):
    output = f'direct rendering: Yes\nOpenGL vendor string: {vendor}\nOpenGL renderer string: Quadro RTX 4000/PCIe/SSE2'
    monkeypatch.setattr(graphics.subprocess, 'run', lambda *a, **kw:
                        subprocess.CompletedProcess(a, 0, output, ''))
    assert graphics.renderer({}, require_nvidia=True) == expected


@pytest.mark.parametrize('error', [FileNotFoundError(), subprocess.TimeoutExpired('probe', 5)])
def test_missing_and_hung_probes_fail_safely(monkeypatch, error):
    def fail(*a, **kw):
        raise error
    monkeypatch.setattr(graphics.subprocess, 'run', fail)
    assert graphics.renderer({}) is None
    assert not graphics.qt_works({})


@pytest.mark.parametrize('code,output,expected', [(0, b'AIRLINK_GL_FRAME_OK', True),
    (-11, b'AIRLINK_GL_FRAME_OK', False), (0, b'', False), (1, b'', False)])
def test_qt_probe_requires_successful_frame(monkeypatch, code, output, expected):
    monkeypatch.setattr(graphics.subprocess, 'run', lambda *a, **kw:
                        subprocess.CompletedProcess(a, code, output, b''))
    assert graphics.qt_works({}) is expected


def test_accelerated_crash_restarts_once_in_raster(monkeypatch):
    launched = []
    monkeypatch.setattr(graphics, 'renderer', lambda env, **kw: 'NVIDIA')
    monkeypatch.setattr(graphics, 'qt_works', lambda env: True)
    class Child:
        def __init__(self, args, env):
            launched.append(env)
        def wait(self):
            return -11 if len(launched) == 1 else 0
    monkeypatch.setattr(graphics.subprocess, 'Popen', Child)
    assert graphics.run_panel({'DISPLAY': ':0'}) == 0
    assert [env['QT_WIDGETS_RHI'] for env in launched] == ['1', '0']


def test_service_stop_does_not_restart_panel(monkeypatch):
    launched, forwarded = [], []
    monkeypatch.setattr(graphics, 'renderer', lambda env, **kw: 'NVIDIA')
    monkeypatch.setattr(graphics, 'qt_works', lambda env: True)
    class Child:
        def __init__(self, args, env):
            launched.append(env)
        def wait(self):
            signal.getsignal(signal.SIGTERM)(signal.SIGTERM, None)
            return -15
        def poll(self):
            return None
        def send_signal(self, sig):
            forwarded.append(sig)
    monkeypatch.setattr(graphics.subprocess, 'Popen', Child)
    previous = signal.getsignal(signal.SIGTERM)
    assert graphics.run_panel({'DISPLAY': ':0'}) == -15
    assert len(launched) == 1 and forwarded == [signal.SIGTERM]
    assert signal.getsignal(signal.SIGTERM) == previous


def hybrid_machine(monkeypatch):
    monkeypatch.setattr(graphics, 'nvidia_providers', lambda env: ['NVIDIA-G0'])
    monkeypatch.setattr(graphics, 'mesa_devices', lambda: ['pci-0000_00_02_0'])
    probes = []

    def renderer(env, **kwargs):
        probes.append(dict(env))
        if env.get('DRI_PRIME'):
            assert '__NV_PRIME_RENDER_OFFLOAD' not in env
            assert '__GLX_VENDOR_LIBRARY_NAME' not in env
            return 'Mesa Intel UHD 630'
        return 'NVIDIA GeForce GTX 1660 Ti'

    monkeypatch.setattr(graphics, 'renderer', renderer)
    monkeypatch.setattr(graphics, 'qt_works', lambda env: True)
    return probes


@pytest.mark.parametrize('codes,expected', [
    ([0], ['NVIDIA GeForce GTX 1660 Ti']),
    ([-11, 0], ['NVIDIA GeForce GTX 1660 Ti', 'Mesa Intel UHD 630']),
    ([-11, -11, 0], ['NVIDIA GeForce GTX 1660 Ti', 'Mesa Intel UHD 630', 'Standard rendering (CPU)']),
    ([-11, -11, 1], ['NVIDIA GeForce GTX 1660 Ti', 'Mesa Intel UHD 630', 'Standard rendering (CPU)']),
])
def test_hybrid_panel_fails_over_nvidia_intel_cpu(monkeypatch, codes, expected):
    probes = hybrid_machine(monkeypatch)
    launched = []

    class Child:
        def __init__(self, args, env):
            launched.append(env)

        def wait(self):
            return codes[len(launched) - 1]

    monkeypatch.setattr(graphics.subprocess, 'Popen', Child)
    assert graphics.run_panel({'DISPLAY': ':0'}) == codes[-1]
    assert [env['AIRLINK_PANEL_RENDERER'].removeprefix('OpenGL compositing — ')
            for env in launched] == expected
    if len(codes) == 1:
        assert len(probes) == 1, 'Healthy NVIDIA must not probe unused fallback GPUs'
    if len(codes) == 3:
        assert not any(key in launched[-1] for key in ('DRI_PRIME', '__NV_PRIME_RENDER_OFFLOAD',
                                                       '__GLX_VENDOR_LIBRARY_NAME'))


def test_hybrid_startup_uses_intel_when_nvidia_qt_probe_fails(monkeypatch):
    hybrid_machine(monkeypatch)
    monkeypatch.setattr(graphics, 'qt_works', lambda env: bool(env.get('DRI_PRIME')))
    result = graphics.select_environment({'DISPLAY': ':0'})
    assert result['AIRLINK_PANEL_RENDERER'] == 'OpenGL compositing — Mesa Intel UHD 630'


def test_stop_during_hardware_probe_never_launches_panel(monkeypatch):
    def renderer(env, **kwargs):
        signal.getsignal(signal.SIGTERM)(signal.SIGTERM, None)
        return 'NVIDIA GeForce GTX 1660 Ti'

    monkeypatch.setattr(graphics, 'renderer', renderer)
    monkeypatch.setattr(graphics, 'qt_works', lambda env: pytest.fail('Probe continued after stop'))
    monkeypatch.setattr(graphics.subprocess, 'Popen', lambda *a, **kw: pytest.fail('Panel started after stop'))
    assert graphics.run_panel({'DISPLAY': ':0'}) == 0
