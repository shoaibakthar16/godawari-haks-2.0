class AnalysisResult {
  final int riskScore;
  final String riskLevel; // LOW | MEDIUM | HIGH
  final String verdict; // REAL | SUSPICIOUS | FAKE
  final int confidencePercent;
  final double voiceFakeProbability;
  final double? faceFakeProbability;
  final String voiceVerdict;
  final String faceVerdict;
  final double scamProbability;
  final String transcript;
  final List<String> matchedPhrases;
  final List<String> reasons;
  final Map<String, double> modelScores;
  final Map<String, double> voiceModelScores;
  final Map<String, double> faceModelScores;
  final String agreement;
  final String voiceAgreement;
  final String faceAgreement;
  final String audioMode;
  final List<String> exifFlags;
  final double? elaScore;
  final int? width;
  final int? height;
  final String? filename;
  final DateTime timestamp;

  AnalysisResult({
    required this.riskScore,
    required this.riskLevel,
    required this.verdict,
    required this.confidencePercent,
    required this.voiceFakeProbability,
    this.faceFakeProbability,
    this.voiceVerdict = 'REAL',
    this.faceVerdict = 'UNAVAILABLE',
    required this.scamProbability,
    required this.transcript,
    required this.matchedPhrases,
    required this.reasons,
    required this.modelScores,
    this.voiceModelScores = const {},
    this.faceModelScores = const {},
    required this.agreement,
    this.voiceAgreement = '',
    this.faceAgreement = '',
    required this.audioMode,
    this.exifFlags = const [],
    this.elaScore,
    this.width,
    this.height,
    this.filename,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  static String _labelFromProb(double prob) {
    if (prob >= 0.70) return 'FAKE';
    if (prob >= 0.35) return 'SUSPICIOUS';
    return 'REAL';
  }

  factory AnalysisResult.fromJson(Map<String, dynamic> json) {
    final rawScores = (json['model_scores'] as Map<String, dynamic>?) ?? const {};
    final parsedScores = rawScores.map(
      (k, v) => MapEntry(k, (v as num?)?.toDouble() ?? 0.0),
    );
    final rawVoiceScores = (json['voice_model_scores'] as Map<String, dynamic>?) ?? const {};
    final parsedVoiceScores = rawVoiceScores.map(
      (k, v) => MapEntry(k, (v as num?)?.toDouble() ?? 0.0),
    );
    final rawFaceScores = (json['face_model_scores'] as Map<String, dynamic>?) ?? const {};
    final parsedFaceScores = rawFaceScores.map(
      (k, v) => MapEntry(k, (v as num?)?.toDouble() ?? 0.0),
    );
    final voiceProb = (json['voice_fake_probability'] as num?)?.toDouble() ?? 0.0;
    final faceProb = (json['face_fake_probability'] as num?)?.toDouble();

    final rawVoiceVerdict = json['voice_verdict'] as String?;
    final rawFaceVerdict = json['face_verdict'] as String?;

    return AnalysisResult(
      riskScore: (json['risk_score'] as num?)?.toInt() ?? 0,
      riskLevel: (json['risk_level'] as String?) ?? 'LOW',
      verdict: (json['verdict'] as String?) ?? 'REAL',
      confidencePercent: (json['confidence_percent'] as num?)?.toInt() ?? 50,
      voiceFakeProbability: voiceProb,
      faceFakeProbability: faceProb,
      voiceVerdict: (rawVoiceVerdict != null && rawVoiceVerdict.isNotEmpty)
          ? rawVoiceVerdict
          : _labelFromProb(voiceProb),
      faceVerdict: (rawFaceVerdict != null && rawFaceVerdict.isNotEmpty && rawFaceVerdict != 'UNAVAILABLE')
          ? rawFaceVerdict
          : (faceProb != null ? _labelFromProb(faceProb) : 'UNAVAILABLE'),
      scamProbability: (json['scam_probability'] as num?)?.toDouble() ?? 0.0,
      transcript: (json['transcript'] as String?) ?? '',
      matchedPhrases: List<String>.from(json['matched_phrases'] ?? const []),
      reasons: List<String>.from(json['reasons'] ?? const []),
      modelScores: parsedScores,
      voiceModelScores: parsedVoiceScores,
      faceModelScores: parsedFaceScores,
      agreement: (json['agreement'] as String?) ?? '',
      voiceAgreement: (json['voice_agreement'] as String?) ?? '',
      faceAgreement: (json['face_agreement'] as String?) ?? '',
      audioMode: (json['audio_mode'] as String?) ?? 'unknown',
      exifFlags: List<String>.from(json['exif_flags'] ?? const []),
      elaScore: (json['ela_score'] as num?)?.toDouble(),
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      filename: json['filename'] as String?,
    );
  }
}

class PrivacyAlertEvent {
  final String device; // Camera | Microphone
  final String appName;
  final bool isAllowed;
  final DateTime timestamp;

  PrivacyAlertEvent({
    required this.device,
    required this.appName,
    required this.isAllowed,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}
