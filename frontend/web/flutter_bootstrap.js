{{flutter_js}}
{{flutter_build_config}}

// Client rendering uses the remote viewer's GPU, independently of server CUDA.
window.airlinkRendering = {renderer: 'CanvasKit', status: 'Unavailable'};
try {
  const canvas = document.createElement('canvas');
  const gl = canvas.getContext('webgl2') || canvas.getContext('webgl');
  if (gl) {
    const debug = gl.getExtension('WEBGL_debug_renderer_info');
    const name = debug ? gl.getParameter(debug.UNMASKED_RENDERER_WEBGL) : '';
    window.airlinkRendering = {
      renderer: 'CanvasKit / WebGL',
      status: /swiftshader|llvmpipe|software/i.test(name)
        ? 'Software driver detected' : name ? 'GPU rendering available' : 'WebGL available · driver hidden',
      device: name || 'Browser does not disclose GPU'
    };
    gl.getExtension('WEBGL_lose_context')?.loseContext();
  }
} catch (_) { /* Engine retains its supported fallback. */ }
_flutter.loader.load({config: {
  renderer: 'canvaskit',
  canvasKitBaseUrl: 'canvaskit/',
  canvasKitForceCpuOnly: false
}});
