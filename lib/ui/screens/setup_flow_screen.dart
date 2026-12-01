import 'package:flutter/material.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Clean 2-step patient onboarding & source connection screen.
class SetupFlowScreen extends StatefulWidget {
  final AppController controller;

  const SetupFlowScreen({super.key, required this.controller});

  @override
  State<SetupFlowScreen> createState() => _SetupFlowScreenState();
}

class _SetupFlowScreenState extends State<SetupFlowScreen> {
  TrackingMode? _selectedMode;
  bool _virtualUseSixtyDay = true;
  String? _localError;

  final TextEditingController _urlCtrl = TextEditingController(text: 'https://');
  final TextEditingController _keyCtrl = TextEditingController();
  final TextEditingController _ageCtrl = TextEditingController(text: '30');
  final TextEditingController _bmiCtrl = TextEditingController(text: '23.0');
  final TextEditingController _basalCtrl = TextEditingController(text: '1.0');
  final TextEditingController _startGlucoseCtrl = TextEditingController(text: '110');

  @override
  void dispose() {
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    _ageCtrl.dispose();
    _bmiCtrl.dispose();
    _basalCtrl.dispose();
    _startGlucoseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      if (_selectedMode != null) ...[
                        IconButton(
                          key: const Key('setup_back_button'),
                          onPressed: widget.controller.isBusy
                              ? null
                              : () {
                                  setState(() {
                                    _selectedMode = null;
                                    _localError = null;
                                  });
                                },
                          icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textPrimary),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 12.0),
                      ],
                      const Expanded(
                        child: Text(
                          'NeuroCGM',
                          style: TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 22.0,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8.0),
                  Text(
                    _selectedMode == null
                        ? 'Choose How You Track Glucose'
                        : _stepTwoHeading(_selectedMode!),
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 14.0,
                    ),
                  ),
                  const SizedBox(height: 20.0),
                  if (_selectedMode == null) _buildStepOne() else _buildStepTwo(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  String _stepTwoHeading(TrackingMode mode) {
    switch (mode) {
      case TrackingMode.apiExternal:
        return 'Connect your external CGM API endpoint.';
      case TrackingMode.apiVirtualDevice:
        return 'Configure your local virtual CGM device.';
      case TrackingMode.manual:
        return 'Set up your manual 5-minute check-in baseline.';
    }
  }

  Widget _buildStepOne() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSourceCard(
          key: const Key('setup_card_api'),
          icon: Icons.cloud_sync_rounded,
          title: 'Connect CGM Sensor (API)',
          description: 'Sync with your external CGM server using your endpoint URL and API key.',
          accent: AppTheme.accentCyan,
          onTap: () => setState(() => _selectedMode = TrackingMode.apiExternal),
        ),
        const SizedBox(height: 14.0),
        _buildSourceCard(
          key: const Key('setup_card_virtual'),
          icon: Icons.sensors_rounded,
          title: 'Local Virtual CGM Device',
          description: 'Start an isolated local CGM API pre-loaded with 2 months of sensor history and Fast-Forward playback.',
          accent: AppTheme.emerald,
          onTap: () => setState(() => _selectedMode = TrackingMode.apiVirtualDevice),
        ),
        const SizedBox(height: 14.0),
        _buildSourceCard(
          key: const Key('setup_card_manual'),
          icon: Icons.edit_calendar_rounded,
          title: 'Manual 5-Minute Tracking',
          description: 'Enter your glucose, meals, and insulin directly every 5 minutes.',
          accent: AppTheme.amber,
          onTap: () => setState(() => _selectedMode = TrackingMode.manual),
        ),
      ],
    );
  }

  Widget _buildSourceCard({
    required Key key,
    required IconData icon,
    required String title,
    required String description,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(16.0),
      child: Container(
        padding: const EdgeInsets.all(18.0),
        decoration: BoxDecoration(
          color: AppTheme.card,
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(color: AppTheme.cardBorder, width: 1.2),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10.0),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12.0),
              ),
              child: Icon(icon, color: accent, size: 22.0),
            ),
            const SizedBox(width: 14.0),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5.0),
                  Text(
                    description,
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8.0),
            const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }

  Widget _buildStepTwo() {
    final controller = widget.controller;
    final errorMsg = _localError ?? controller.lastErrorMessage;

    return Container(
      padding: const EdgeInsets.all(18.0),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_selectedMode == TrackingMode.apiExternal) ..._buildExternalApiForm(),
          if (_selectedMode == TrackingMode.apiVirtualDevice) ..._buildVirtualCgmForm(),
          if (_selectedMode == TrackingMode.manual) ..._buildManualForm(),

          if (controller.isBusy && controller.setupProgressMessage != null) ...[
            const SizedBox(height: 16.0),
            Row(
              children: [
                const SizedBox(
                  width: 16.0,
                  height: 16.0,
                  child: CircularProgressIndicator(strokeWidth: 2.0, color: AppTheme.accentCyan),
                ),
                const SizedBox(width: 10.0),
                Expanded(
                  child: Text(
                    controller.setupProgressMessage!,
                    style: const TextStyle(color: AppTheme.accentCyan, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],

          if (errorMsg != null && errorMsg.isNotEmpty) ...[
            const SizedBox(height: 14.0),
            Container(
              padding: const EdgeInsets.all(12.0),
              decoration: BoxDecoration(
                color: AppTheme.crimson.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10.0),
                border: Border.all(color: AppTheme.crimson.withValues(alpha: 0.5)),
              ),
              child: Text(
                errorMsg,
                style: const TextStyle(color: AppTheme.crimson, fontSize: 12.0),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildExternalApiForm() {
    final busy = widget.controller.isBusy;
    return [
      _buildTextField(label: 'Server URL', controller: _urlCtrl, hint: 'https://cgm.example.com', key: const Key('api_url_input')),
      const SizedBox(height: 12.0),
      _buildTextField(label: 'API Key', controller: _keyCtrl, hint: 'Enter X-API-Key token', obscure: true, key: const Key('api_key_input')),
      const SizedBox(height: 12.0),
      Row(
        children: [
          Expanded(child: _buildNumberField(label: 'Age (Optional)', controller: _ageCtrl, hint: '30')),
          const SizedBox(width: 12.0),
          Expanded(child: _buildNumberField(label: 'BMI (Optional)', controller: _bmiCtrl, hint: '23.0')),
        ],
      ),
      const SizedBox(height: 18.0),
      ElevatedButton(
        key: const Key('connect_external_api_button'),
        onPressed: busy ? null : _submitExternalApi,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.accentCyan,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(vertical: 14.0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
        ),
        child: const Text('Connect & Sync 60-Day History', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
    ];
  }

  List<Widget> _buildVirtualCgmForm() {
    final busy = widget.controller.isBusy;
    return [
      const Text(
        'Baseline Calibration Source',
        style: TextStyle(color: AppTheme.textPrimary, fontSize: 13.0, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 10.0),
      _buildBaselineOption(
        title: 'Sync 60-Day Device History',
        subtitle: 'Computes personalized baseline statistics directly from 2 months of virtual sensor readings.',
        selected: _virtualUseSixtyDay,
        onTap: () => setState(() => _virtualUseSixtyDay = true),
      ),
      const SizedBox(height: 10.0),
      _buildBaselineOption(
        title: 'Use General Patient Baseline',
        subtitle: 'Applies standard adult cohort defaults immediately without personal optimization.',
        selected: !_virtualUseSixtyDay,
        onTap: () => setState(() => _virtualUseSixtyDay = false),
      ),
      const SizedBox(height: 14.0),
      Row(
        children: [
          Expanded(child: _buildNumberField(label: 'Age (Optional)', controller: _ageCtrl, hint: '30')),
          const SizedBox(width: 12.0),
          Expanded(child: _buildNumberField(label: 'BMI (Optional)', controller: _bmiCtrl, hint: '23.0')),
        ],
      ),
      const SizedBox(height: 18.0),
      ElevatedButton(
        key: const Key('start_virtual_cgm_button'),
        onPressed: busy ? null : _submitVirtualCgm,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.emerald,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(vertical: 14.0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
        ),
        child: const Text('Start Virtual CGM & Connect', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
    ];
  }

  Widget _buildBaselineOption({
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12.0),
      child: Container(
        padding: const EdgeInsets.all(12.0),
        decoration: BoxDecoration(
          color: selected ? AppTheme.emerald.withValues(alpha: 0.12) : AppTheme.background,
          borderRadius: BorderRadius.circular(12.0),
          border: Border.all(
            color: selected ? AppTheme.emerald : AppTheme.cardBorder,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: selected ? AppTheme.emerald : AppTheme.textMuted,
              size: 20.0,
            ),
            const SizedBox(width: 10.0),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13.0, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3.0),
                  Text(subtitle, style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5, height: 1.3)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildManualForm() {
    final busy = widget.controller.isBusy;
    return [
      Row(
        children: [
          Expanded(child: _buildNumberField(label: 'Starting Glucose (mg/dL)', controller: _startGlucoseCtrl, hint: '110')),
          const SizedBox(width: 12.0),
          Expanded(child: _buildNumberField(label: 'Typical Basal (U/hr)', controller: _basalCtrl, hint: '1.0')),
        ],
      ),
      const SizedBox(height: 12.0),
      Row(
        children: [
          Expanded(child: _buildNumberField(label: 'Age (Years)', controller: _ageCtrl, hint: '30')),
          const SizedBox(width: 12.0),
          Expanded(child: _buildNumberField(label: 'BMI (kg/m²)', controller: _bmiCtrl, hint: '23.0')),
        ],
      ),
      const SizedBox(height: 18.0),
      ElevatedButton(
        key: const Key('start_manual_button'),
        onPressed: busy ? null : _submitManualSetup,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.amber,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(vertical: 14.0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
        ),
        child: const Text('Apply General Patient Baseline & Start', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
    ];
  }

  Widget _buildTextField({
    required String label,
    required TextEditingController controller,
    required String hint,
    bool obscure = false,
    Key? key,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6.0),
        TextField(
          key: key,
          controller: controller,
          obscureText: obscure,
          style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13.5),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Colors.white24),
            filled: true,
            fillColor: AppTheme.background,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10.0), borderSide: const BorderSide(color: AppTheme.cardBorder)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10.0), borderSide: const BorderSide(color: AppTheme.cardBorder)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10.0), borderSide: const BorderSide(color: AppTheme.accentCyan)),
          ),
        ),
      ],
    );
  }

  Widget _buildNumberField({
    required String label,
    required TextEditingController controller,
    required String hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6.0),
        TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Colors.white24),
            filled: true,
            fillColor: AppTheme.background,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 11.0),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10.0), borderSide: const BorderSide(color: AppTheme.cardBorder)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10.0), borderSide: const BorderSide(color: AppTheme.cardBorder)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10.0), borderSide: const BorderSide(color: AppTheme.accentCyan)),
          ),
        ),
      ],
    );
  }

  Future<void> _submitExternalApi() async {
    final url = _urlCtrl.text.trim();
    final key = _keyCtrl.text.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      setState(() => _localError = 'Please enter a valid http:// or https:// endpoint URL.');
      return;
    }
    if (key.isEmpty) {
      setState(() => _localError = 'API Key is required.');
      return;
    }
    setState(() => _localError = null);

    try {
      await widget.controller.connectExternalApi(
        baseUrl: url,
        apiKey: key,
        age: double.tryParse(_ageCtrl.text) ?? 30.0,
        bmi: double.tryParse(_bmiCtrl.text) ?? 23.0,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _localError = e.toString());
      }
    }
  }

  Future<void> _submitVirtualCgm() async {
    setState(() => _localError = null);
    try {
      await widget.controller.startVirtualCgmDevice(
        useSixtyDayHistory: _virtualUseSixtyDay,
        age: double.tryParse(_ageCtrl.text) ?? 30.0,
        bmi: double.tryParse(_bmiCtrl.text) ?? 23.0,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _localError = e.toString());
      }
    }
  }

  Future<void> _submitManualSetup() async {
    final startCgm = double.tryParse(_startGlucoseCtrl.text);
    if (startCgm == null || startCgm < 40 || startCgm > 400) {
      setState(() => _localError = 'Starting glucose must be between 40 and 400 mg/dL.');
      return;
    }
    setState(() => _localError = null);

    await widget.controller.startManualTracking(
      initialCgm: startCgm,
      age: double.tryParse(_ageCtrl.text) ?? 30.0,
      bmi: double.tryParse(_bmiCtrl.text) ?? 23.0,
      dailyBasalPerHr: double.tryParse(_basalCtrl.text) ?? 1.0,
    );
  }
}
