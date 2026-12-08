"""Tunable constants of the reconstruction pipeline (mirrors lib/core/constants)."""

# Affinity weights (guide section 8) and assignment threshold.
W_TIME = 0.35
W_GEO = 0.25
W_MODEL = 0.20
W_ENTITY = 0.15
W_APP = 0.05
AFFINITY_THRESHOLD = 0.45
TAU_S = 1800.0
GEO_BASE_M = 150.0
# Share of the geo kernel a signal is allowed to contribute, by (source, kind).
# EXIF GPS is "medium" reliability and can be a stale last-known fix, so it must
# not be able to veto time/semantic membership (it is checked for contradiction later).
GEO_TRUST = {("photo", "exif"): 0.4}

# Stay points.
STAY_RADIUS_M = 150.0
STAY_MIN_S = 600

# Anchors, merging, calendar shells.
MIN_APP_SESSION_S = 120
MIN_AUDIO_S = 60
MERGE_GAP_S = 1200
MERGE_SIM = 0.6
SHELL_MATCH_OVERLAP = 0.5
PARENT_SLACK_S = 300

# Alignment.
SIGMA_CAL_S = 30.0
CALIBRATION_MIN_PAIRS = 5
CALIBRATION_AGREE_S = 120.0
WIDEN_CAP_S = 900.0

# Confidence.
DIVERSITY_FIRST = 1.0
DIVERSITY_REPEAT = 0.3
CONTRADICTION_PENALTY = 0.5
BAND_STRONG = 0.85
BAND_LIKELY = 0.60
BAND_WEAK = 0.35

# Inference.
INFERENCE_CAP = 0.65
PLANNED_CAP = 0.40
GAP_INFER_MIN_S = 600
IDLE_MIN_S = 2700
SETUP_MIN_S = 900
SETUP_MAX_S = 2700
WALK_SPEED_MPS = 1.4
MIN_TRANSIT_M = 30.0
MAX_TRANSIT_M = 2000.0
RULE_PRIORS = {
    "R-TRANSIT": 0.85,
    "R-SETUP": 0.75,
    "R-IDLE": 0.50,
    "R-PLANNED": 0.60,
    "R-SEQUENCE": 0.70,
}

# Contradictions.
SPATIAL_MARGIN_M = 100.0
DEFAULT_PHOTO_LOC_SIGMA_M = 50.0
