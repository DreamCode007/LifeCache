/// Tunable constants of the deterministic reconstruction pipeline.
///
/// These mirror `backend/app/pipeline/constants.py` one-to-one so the on-device
/// engine and the evaluation harness always agree.
abstract final class PipelineConstants {
  // Affinity weights (architecture guide, section 8) and assignment threshold.
  static const double wTime = 0.35;
  static const double wGeo = 0.25;
  static const double wModel = 0.20;
  static const double wEntity = 0.15;
  static const double wApp = 0.05;
  static const double affinityThreshold = 0.45;
  static const double tauS = 1800.0;
  static const double geoBaseM = 150.0;

  /// Share of the geo kernel a signal may contribute, keyed by `source:kind`.
  /// EXIF GPS is only "medium" reliability (it can be a stale last-known fix), so it must not be
  /// able to veto time/semantic membership. It is checked for contradictions afterwards.
  static const Map<String, double> geoTrust = {'photo:exif': 0.4};

  // Stay points.
  static const double stayRadiusM = 150.0;
  static const int stayMinS = 600;

  // Anchors, merging, calendar shells.
  static const int minAppSessionS = 120;
  static const int minAudioS = 60;
  static const int mergeGapS = 1200;
  static const double mergeSim = 0.6;
  static const double shellMatchOverlap = 0.5;
  static const int parentSlackS = 300;

  // Alignment.
  static const double sigmaCalS = 30.0;
  static const int calibrationMinPairs = 5;
  static const double calibrationAgreeS = 120.0;
  static const double widenCapS = 900.0;

  // Confidence.
  static const double diversityFirst = 1.0;
  static const double diversityRepeat = 0.3;
  static const double contradictionPenalty = 0.5;
  static const double bandStrong = 0.85;
  static const double bandLikely = 0.60;
  static const double bandWeak = 0.35;

  // Inference.
  static const double inferenceCap = 0.65;
  static const double plannedCap = 0.40;
  static const double confirmedInferenceConfidence = 0.90;
  static const int gapInferMinS = 600;
  static const int idleMinS = 2700;
  static const int setupMinS = 900;
  static const int setupMaxS = 2700;
  static const double walkSpeedMps = 1.4;
  static const double minTransitM = 30.0;
  static const double maxTransitM = 2000.0;
  static const Map<String, double> rulePriors = {
    'R-TRANSIT': 0.85,
    'R-SETUP': 0.75,
    'R-IDLE': 0.50,
    'R-PLANNED': 0.60,
    'R-SEQUENCE': 0.70,
  };

  // Contradictions.
  static const double spatialMarginM = 100.0;
  static const double defaultPhotoLocSigmaM = 50.0;

  // Timeline assembly.
  static const int nodeMergeWindowS = 90;
  static const int gapBarMinS = 600;

  // Embeddings.
  static const int embedDim = 384;
  static const String embedModelId = 'hash384-v1';
}

/// Insight thresholds (architecture guide, section 14.5).
abstract final class InsightConstants {
  static const double minConfidence = 0.6;
  static const int minSupportingEvents = 3;
  static const int cooldownDays = 7;
  static const int lookbackDays = 30;
}
