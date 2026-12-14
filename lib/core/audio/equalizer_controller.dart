import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../settings/app_settings.dart';
import 'audio_providers.dart';

/// Equalizer presets defined at five reference frequencies and interpolated
/// (on a log-frequency scale) onto however many bands the device offers.
const Map<String, List<double>> equalizerPresets = {
  'Flat': [0, 0, 0, 0, 0],
  'Bass boost': [6, 4, 0, 0, 0],
  'Bass reducer': [-6, -3, 0, 0, 0],
  'Vocal': [-2, 0, 3, 4, 1],
  'Treble boost': [0, 0, 0, 3, 6],
  'Rock': [5, 2, -1, 2, 4],
  'Pop': [-1, 2, 4, 2, -1],
  'Jazz': [3, 1, -1, 1, 3],
  'Classical': [4, 2, 0, 2, 3],
  'Electronic': [5, 3, 0, 2, 4],
  'Hip-hop': [5, 4, 0, 1, 3],
  'Acoustic': [3, 1, 1, 2, 2],
};

const List<double> _presetFrequencies = [60, 230, 910, 3600, 14000];

double presetGainAt(List<double> preset, double frequency) {
  final x = log(
    frequency.clamp(_presetFrequencies.first, _presetFrequencies.last),
  );
  for (var i = 0; i < _presetFrequencies.length - 1; i++) {
    final a = log(_presetFrequencies[i]);
    final b = log(_presetFrequencies[i + 1]);
    if (x <= b) {
      final t = (x - a) / (b - a);
      return preset[i] + (preset[i + 1] - preset[i]) * t;
    }
  }
  return preset.last;
}

@immutable
class EqualizerState {
  const EqualizerState({
    required this.available,
    this.enabled = false,
    this.gains = const [],
    this.boost = 0,
    this.preset = 'Flat',
  });

  /// False on iOS (no system equalizer exposed by just_audio there).
  final bool available;
  final bool enabled;

  /// Saved per-band gains in dB (applied once the device reports its bands).
  final List<double> gains;

  /// Loudness boost in dB (0 = off).
  final double boost;
  final String preset;

  EqualizerState copyWith({
    bool? enabled,
    List<double>? gains,
    double? boost,
    String? preset,
  }) => EqualizerState(
    available: available,
    enabled: enabled ?? this.enabled,
    gains: gains ?? this.gains,
    boost: boost ?? this.boost,
    preset: preset ?? this.preset,
  );
}

class EqualizerController extends Notifier<EqualizerState> {
  static const _kEnabled = 'eq.enabled';
  static const _kGains = 'eq.gains';
  static const _kBoost = 'eq.boost';
  static const _kPreset = 'eq.preset';

  AndroidEqualizer? get _equalizer => ref.read(audioHandlerProvider).equalizer;
  AndroidLoudnessEnhancer? get _enhancer =>
      ref.read(audioHandlerProvider).loudnessEnhancer;

  @override
  EqualizerState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final handler = ref.watch(audioHandlerProvider);
    final equalizer = handler.equalizer;
    if (equalizer == null) return const EqualizerState(available: false);

    final saved = EqualizerState(
      available: true,
      enabled: prefs.getBool(_kEnabled) ?? false,
      gains: (prefs.getStringList(_kGains) ?? const [])
          .map((g) => double.tryParse(g) ?? 0)
          .toList(),
      boost: prefs.getDouble(_kBoost) ?? 0,
      preset: prefs.getString(_kPreset) ?? 'Flat',
    );

    equalizer.setEnabled(saved.enabled);
    handler.loudnessEnhancer?.setEnabled(saved.boost > 0);
    handler.loudnessEnhancer?.setTargetGain(saved.boost);
    // Band layout is only known after the player first loads audio.
    equalizer.parameters.then((params) {
      for (var i = 0; i < params.bands.length && i < saved.gains.length; i++) {
        params.bands[i].setGain(
          saved.gains[i].clamp(params.minDecibels, params.maxDecibels),
        );
      }
    });
    return saved;
  }

  void _persist(EqualizerState s) {
    final prefs = ref.read(sharedPreferencesProvider);
    prefs.setBool(_kEnabled, s.enabled);
    prefs.setStringList(
      _kGains,
      s.gains.map((g) => g.toStringAsFixed(2)).toList(),
    );
    prefs.setDouble(_kBoost, s.boost);
    prefs.setString(_kPreset, s.preset);
  }

  Future<void> setEnabled(bool enabled) async {
    state = state.copyWith(enabled: enabled);
    _persist(state);
    await _equalizer?.setEnabled(enabled);
  }

  Future<void> setBandGain(
    AndroidEqualizerParameters params,
    int band,
    double gain,
  ) async {
    final gains = List<double>.generate(
      params.bands.length,
      (i) => i < state.gains.length ? state.gains[i] : params.bands[i].gain,
    );
    gains[band] = gain;
    state = state.copyWith(gains: gains, preset: 'Custom');
    _persist(state);
    await params.bands[band].setGain(gain);
  }

  Future<void> applyPreset(
    AndroidEqualizerParameters params,
    String name,
  ) async {
    final preset = equalizerPresets[name];
    if (preset == null) return;
    final gains = [
      for (final band in params.bands)
        presetGainAt(
          preset,
          band.centerFrequency,
        ).clamp(params.minDecibels, params.maxDecibels),
    ];
    state = state.copyWith(gains: gains, preset: name, enabled: true);
    _persist(state);
    await _equalizer?.setEnabled(true);
    for (var i = 0; i < gains.length; i++) {
      await params.bands[i].setGain(gains[i]);
    }
  }

  Future<void> setBoost(double db) async {
    state = state.copyWith(boost: db);
    _persist(state);
    await _enhancer?.setEnabled(db > 0);
    await _enhancer?.setTargetGain(db);
  }
}

final equalizerProvider = NotifierProvider<EqualizerController, EqualizerState>(
  EqualizerController.new,
);
