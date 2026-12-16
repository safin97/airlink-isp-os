import 'package:flutter/material.dart';
import 'api.dart';
import 'app_language.dart';

class PerformanceSettings extends StatefulWidget {
  const PerformanceSettings({super.key, required this.api});
  final Api api;

  @override
  State<PerformanceSettings> createState() => _PerformanceSettingsState();
}

class _PerformanceSettingsState extends State<PerformanceSettings> {
  final form = GlobalKey<FormState>();
  final gpu = TextEditingController();
  final cpu = TextEditingController();
  final ram = TextEditingController();
  final interval = TextEditingController();
  Map<String, dynamic>? data;
  String backend = 'auto';
  String? error;
  String? message;
  bool busy = false;

  Map get hardware => data?['hardware'] as Map? ?? {};
  bool get supported => data?['supported'] == true;
  bool get cudaReady => hardware['cuda_ready'] == true;

  @override
  void initState() {
    super.initState();
    if (widget.api.user?['role'] == 'owner') load();
  }

  @override
  void dispose() {
    for (final controller in [gpu, cpu, ram, interval]) {
      controller.dispose();
    }
    super.dispose();
  }

  void populate(Map<String, dynamic> value) {
    data = value;
    final settings = value['settings'] as Map? ?? {};
    backend = '${settings['backend'] ?? 'auto'}';
    if (!['auto', 'cpu', 'cuda'].contains(backend)) backend = 'auto';
    gpu.text = '${settings['gpu_memory_mib'] ?? 1024}';
    cpu.text = '${settings['cpu_percent'] ?? ''}';
    ram.text = '${settings['ram_mib'] ?? ''}';
    interval.text = '${settings['interval_seconds'] ?? 15}';
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = Map<String, dynamic>.from(
        await widget.api.request('/system/performance'),
      );
      if (mounted) setState(() => populate(value));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy || !supported || !form.currentState!.validate()) return;
    final values = {
      'backend': backend,
      'gpu_memory_mib': int.parse(gpu.text.trim()),
      'cpu_percent': int.parse(cpu.text.trim()),
      'ram_mib': int.parse(ram.text.trim()),
      'interval_seconds': int.parse(interval.text.trim()),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('Apply performance limits?'),
        content: AppText(
          'GPU memory: ${values['gpu_memory_mib']} MiB\nCPU: ${values['cpu_percent']}% (100% = one core)\nRAM: ${values['ram_mib']} MiB\nRefresh: ${values['interval_seconds']} seconds\n\nThe analytics service will restart and rebuild its cache. Analytics uses database results while it warms up. A low RAM limit can cause analytics to restart.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('Apply and restart analytics'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      final result = Map<String, dynamic>.from(
        await widget.api.request(
          '/system/performance',
          method: 'PUT',
          body: values,
        ),
      );
      if (mounted) {
        setState(() {
          populate(result);
          message = result['applied'] == true
              ? 'Limits applied. Analytics service is running; performance readings will update after its next cycle.'
              : 'Check the current settings to confirm the result.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error =
              '$e\nRefresh settings to check the current limits before trying again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget numberField(
    String key,
    String label,
    TextEditingController controller,
    int minimum,
    int maximum,
    String help, {
    bool available = true,
  }) => SizedBox(
    width: 320,
    child: TextFormField(
      key: ValueKey(key),
      controller: controller,
      enabled: supported && !busy && available,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        helperText: help,
        helperMaxLines: 4,
        border: const OutlineInputBorder(),
      ),
      validator: (text) {
        final value = int.tryParse(text?.trim() ?? '');
        if (value == null || value < minimum || value > maximum) {
          return 'Enter a whole number from $minimum to $maximum';
        }
        return null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.api.user?['role'] != 'owner') return const SizedBox.shrink();
    final analytics = data?['analytics'] as Map? ?? {};
    final actualGpu = analytics['memory_limit_bytes'];
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppText(
            'Choose how much GPU memory, CPU time and RAM AirLink analytics may use. These are maximum limits, not target utilization.',
          ),
          const SizedBox(height: 12),
          const AppText(
            'Device polling, the database and browser rendering keep their own resource usage.',
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          if (data?['reason'] != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: AppText('${data!['reason']}'),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: AppText(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: AppText(message!),
            ),
          if (data != null) ...[
            AppText(
              'This PC: ${hardware['logical_cpus']} logical CPUs · ${hardware['ram_total_mib']} MiB RAM',
            ),
            AppText('Analytics service: ${data!['state']}'),
            const SizedBox(height: 20),
            SizedBox(
              width: 320,
              child: DropdownButtonFormField<String>(
                key: ValueKey('analytics-backend-$backend'),
                initialValue: backend,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Analytics processor',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'auto',
                    child: AppText('Auto (CPU or NVIDIA CUDA)'),
                  ),
                  const DropdownMenuItem(value: 'cpu', child: AppText('CPU')),
                  DropdownMenuItem(
                    value: 'cuda',
                    enabled: cudaReady,
                    child: const AppText('NVIDIA CUDA'),
                  ),
                ],
                onChanged: supported && !busy
                    ? (value) => setState(() => backend = value!)
                    : null,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 20,
              runSpacing: 20,
              children: [
                numberField(
                  'gpu-memory',
                  'GPU memory limit (MiB)',
                  gpu,
                  64,
                  4096,
                  '64–4096 MiB for analytics allocations. Graphics and CUDA runtime memory are separate.',
                  available: cudaReady && backend != 'cpu',
                ),
                numberField(
                  'cpu-limit',
                  'CPU limit (%)',
                  cpu,
                  25,
                  (hardware['cpu_max_percent'] as num? ?? 100).toInt(),
                  '100% = one logical CPU; 200% = two. Maximum on this PC: ${hardware['cpu_max_percent']}%.',
                ),
                numberField(
                  'ram-limit',
                  'RAM limit (MiB)',
                  ram,
                  512,
                  (hardware['ram_max_mib'] as num? ?? 512).toInt(),
                  'Maximum on this PC: ${hardware['ram_max_mib']} MiB. Leaves RAM for the OS and other AirLink services.',
                ),
                numberField(
                  'refresh-interval',
                  'Analytics refresh interval (seconds)',
                  interval,
                  5,
                  60,
                  '5–60 seconds between analytics cycles. A shorter interval can use more CPU.',
                ),
              ],
            ),
            const SizedBox(height: 16),
            AppText(
              cudaReady
                  ? 'The effective GPU limit may be lower: AirLink reserves 512 MiB of free VRAM and uses at most one third of total VRAM. Auto chooses CPU when it is faster.'
                  : 'GPU controls require a working NVIDIA driver and the AirLink CUDA runtime. CPU analytics remains available on an installed AirLink PC.',
            ),
            if (analytics['status'] == 'ready' &&
                analytics['cuda_available'] == true &&
                actualGpu is num)
              AppText(
                'Current effective GPU allocation limit: ${(actualGpu / 1048576).toStringAsFixed(0)} MiB',
              ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton.icon(
                  key: const ValueKey('save-performance'),
                  onPressed: supported && !busy ? save : null,
                  icon: const Icon(Icons.save_outlined),
                  label: const AppText('Save and apply'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh),
                  label: const AppText('Refresh settings'),
                ),
              ],
            ),
          ] else if (!busy)
            TextButton(onPressed: load, child: const AppText('Try again')),
        ],
      ),
    );
  }
}
