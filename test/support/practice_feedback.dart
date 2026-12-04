import 'package:pathwise/logic/haptic_service.dart';
import 'package:pathwise/logic/sound_service.dart';
import 'package:pathwise/model/app_model.dart';

class PracticeFeedbackModel extends AppModel {
  PracticeFeedbackModel({required super.storage, required super.snapshot});

  final events = <(HapticEvent?, SoundEvent?)>[];
  int rejections = 0;

  @override
  void feedback(HapticEvent? hapticEvent, SoundEvent? soundEvent) {
    events.add((hapticEvent, soundEvent));
  }

  @override
  void rejectHaptic([Object? token]) => rejections++;
}
