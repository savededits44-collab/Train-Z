import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/trainer_onboarding_service.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'trainer_onboarding_status_screen.dart';

/// Trainer onboarding & resubmission form backed by `saveTrainerDraft` and
/// `submitApplication` Cloud Functions + private Storage document paths.
class TrainerApplicationFormScreen extends StatefulWidget {
  final String? trainerId;
  const TrainerApplicationFormScreen({super.key, this.trainerId});

  @override
  State<TrainerApplicationFormScreen> createState() =>
      _TrainerApplicationFormScreenState();
}

class _TrainerApplicationFormScreenState
    extends State<TrainerApplicationFormScreen> {
  final _service = TrainerOnboardingService.instance;
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _expCtrl = TextEditingController(text: '2');
  final _rateCtrl = TextEditingController(text: '600');
  final _hoursCtrl = TextEditingController(text: '06:00-11:00, 16:00-20:00');
  final _specCtrl = TextEditingController(text: 'Strength Training, Weight Loss');

  final Set<String> _workingDays = {'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'};
  String? _trainsGenderPreference; // Required for new applications: 'MEN' | 'WOMEN' | 'ANYONE'
  String? _idProofPath;
  final List<String> _certPaths = [];
  bool _busy = false;
  bool _uploadingDoc = false;

  String get _uid => widget.trainerId ?? AuthService().currentUser?.uid ?? '';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _cityCtrl.dispose();
    _bioCtrl.dispose();
    _expCtrl.dispose();
    _rateCtrl.dispose();
    _hoursCtrl.dispose();
    _specCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontFamily: 'Outfit')),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _pickAndUpload({required bool isIdProof}) async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
    );
    if (result.isEmpty || result.first.path == null) return;
    final file = File(result.first.path!);

    setState(() => _uploadingDoc = true);
    try {
      final path = isIdProof
          ? await _service.uploadIdProof(trainerId: _uid, file: file)
          : await _service.uploadCertification(trainerId: _uid, file: file);
      if (!mounted) return;
      setState(() {
        if (isIdProof) {
          _idProofPath = path;
        } else {
          _certPaths.add(path);
        }
      });
      _toast(isIdProof ? 'ID proof uploaded securely.' : 'Certification uploaded securely.');
    } catch (e) {
      _toast('Upload failed: $e');
    } finally {
      if (mounted) setState(() => _uploadingDoc = false);
    }
  }

  Future<void> _save({required bool submit}) async {
    if (_busy || _uploadingDoc) return;
    final specialties = _specCtrl.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    if (submit) {
      if (_trainsGenderPreference == null) {
        _toast('Please choose whom you train (Men, Women, or Anyone).');
        return;
      }
      if (_workingDays.isEmpty || _hoursCtrl.text.trim().isEmpty) {
        _toast('Working days and working hours are mandatory.');
        return;
      }
      if (specialties.isEmpty) {
        _toast('Please add at least one specialty.');
        return;
      }
    }
    setState(() => _busy = true);
    try {

      await _service.saveDraft(
        displayName: _nameCtrl.text.trim(),
        phoneNumber: _phoneCtrl.text.trim(),
        cityId: _cityCtrl.text.trim(),
        bio: _bioCtrl.text.trim(),
        specialties: specialties,
        experienceYears: double.tryParse(_expCtrl.text.trim()) ?? 0,
        hourlyRate: int.tryParse(_rateCtrl.text.trim()) ?? 500,
        idProofPath: _idProofPath,
        certificationPaths: _certPaths,
        workingDays: _workingDays.toList(),
        workingHours: _hoursCtrl.text.trim(),
        trainsGenderPreference: _trainsGenderPreference,
      );

      if (submit) {
        await _service.submitApplication();
        HapticFeedback.mediumImpact();
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          appleRoute(TrainerOnboardingStatusScreen(trainerId: _uid)),
          (route) => false,
        );
      } else {
        _toast('Draft saved.');
      }
    } catch (e) {
      _toast('Error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Iconsax.arrow_left, color: kDark),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'Trainer Application',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: kDark,
          ),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        physics: const BouncingScrollPhysics(),
        children: [
          AppTextField(controller: _nameCtrl, label: 'Full Name *', icon: Iconsax.user),
          const SizedBox(height: 12),
          AppTextField(
            controller: _phoneCtrl,
            label: 'Phone Number *',
            icon: Iconsax.call,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 12),
          AppTextField(controller: _cityCtrl, label: 'City / Area *', icon: Iconsax.location),
          const SizedBox(height: 12),
          AppTextField(
            controller: _bioCtrl,
            label: 'Bio (min 15 chars) *',
            icon: Iconsax.document_text,
            maxLines: 3,
          ),
          const SizedBox(height: 12),
          AppTextField(
            controller: _specCtrl,
            label: 'Specialties (comma-separated) *',
            icon: Iconsax.award,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AppTextField(
                  controller: _expCtrl,
                  label: 'Experience (yrs) *',
                  icon: Iconsax.timer_1,
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppTextField(
                  controller: _rateCtrl,
                  label: 'Price / Session (₹) *',
                  icon: Iconsax.wallet_2,
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'WHO DO YOU TRAIN? *',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: kGrey,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: const [
              ('MEN', 'Men'),
              ('WOMEN', 'Women'),
              ('ANYONE', 'Anyone'),
            ].map((option) {
              final selected = _trainsGenderPreference == option.$1;
              return ChoiceChip(
                label: Text(option.$2),
                selected: selected,
                selectedColor: kDark,
                backgroundColor: kField,
                labelStyle: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? kLime : kDark,
                ),
                onSelected: (_) => setState(() {
                  _trainsGenderPreference = option.$1;
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          const Text(
            'WEEKLY WORKING DAYS',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: kGrey,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: days.map((d) {
              final active = _workingDays.contains(d);
              return FilterChip(
                label: Text(d),
                selected: active,
                selectedColor: kDark,
                labelStyle: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 11,
                  color: active ? kLime : kDark,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (v) => setState(() {
                  if (v) {
                    _workingDays.add(d);
                  } else {
                    _workingDays.remove(d);
                  }
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          AppTextField(
            controller: _hoursCtrl,
            label: 'Working Hours',
            icon: Iconsax.clock,
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: _uploadingDoc ? null : () => _pickAndUpload(isIdProof: true),
            icon: const Icon(Iconsax.shield_tick, color: kDark, size: 18),
            label: Text(
              _idProofPath != null ? 'ID Proof Uploaded ✓' : 'Upload ID Proof (PDF / Image) *',
              style: const TextStyle(fontFamily: 'Outfit', color: kDark),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _uploadingDoc ? null : () => _pickAndUpload(isIdProof: false),
            icon: const Icon(Iconsax.document_upload, color: kDark, size: 18),
            label: Text(
              _certPaths.isNotEmpty
                  ? 'Certifications Uploaded (${_certPaths.length}) — Add More'
                  : 'Upload Certification (PDF / Image) *',
              style: const TextStyle(fontFamily: 'Outfit', color: kDark),
            ),
          ),
          if (_uploadingDoc)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(color: kDark),
            ),
          const SizedBox(height: 24),
          AppPrimaryButton(
            label: 'Submit for Review',
            loading: _busy,
            onTap: () => _save(submit: true),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: _busy ? null : () => _save(submit: false),
            child: const Text(
              'Save as Draft',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: kDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
