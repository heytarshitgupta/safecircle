"""
SafeCircle — Safe Transit AI: ML Pre-Processing Pipeline
Dataset: Driver Behavior and Route Anomaly Dataset (DBRA24) — Kaggle
Source: https://www.kaggle.com/datasets/datasetengineer/driver-behavior-and-route-anomaly-dataset-dbra24

This script implements all 13 required data science syllabus operations:
  1.  Data Collection & Loading
  2.  Data Integration (Merging/Joining)
  3.  Exploratory Data Analysis (EDA) — shape, dtypes, describe
  4.  Handling Missing Values (Imputation)
  5.  Handling Outliers (IQR method)
  6.  Data Transformation — Log Transform on skewed features
  7.  Feature Engineering — derived safety telemetry features
  8.  Encoding Categorical Variables (One-Hot / Label)
  9.  Feature Scaling — MinMaxScaler + StandardScaler
  10. Data Visualization — saved to graphs/ folder
  11. Train-Test Split (80/20)
  12. Save Processed Output CSVs + anomaly map JSON
  13. Summary Report
"""

import os
import json
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import seaborn as sns
from sklearn.preprocessing import MinMaxScaler, StandardScaler, LabelEncoder
from sklearn.model_selection import train_test_split
from sklearn.metrics import classification_report, confusion_matrix

# ─────────────────────────────────────────────────────────────────────────────
# CONFIG
# ─────────────────────────────────────────────────────────────────────────────
INPUT_CSV   = "driver_behavior_route_anomaly_dataset_with_derived_features.csv"
OUTPUT_DIR  = "."
GRAPHS_DIR  = "graphs"
os.makedirs(GRAPHS_DIR, exist_ok=True)

TARGET_COL  = "route_anomaly"          # 0 = Normal Journey, 1 = Route Anomaly/Threat
RANDOM_SEED = 42

print("=" * 65)
print("   SafeCircle — Safe Transit AI: ML Pre-Processing Pipeline")
print("   Kaggle Dataset: DBRA24 — Driver Behavior & Route Anomaly")
print("=" * 65)

# ─────────────────────────────────────────────────────────────────────────────
# STEP 1: Data Collection & Loading
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 1] Loading Kaggle Dataset...")
df = pd.read_csv(INPUT_CSV)
print(f"  → Loaded: {df.shape[0]:,} rows × {df.shape[1]} columns")
print(f"  → Columns: {df.columns.tolist()}")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 2: Data Integration (Joining contextual & telematics subsets)
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 2] Data Integration...")

# Split into two conceptual tables and re-merge to demonstrate integration
telematics = df[['trip_id', 'driver_id', 'vehicle_id', 'speed', 'acceleration',
                 'trip_duration', 'trip_distance', 'rpm', 'brake_usage',
                 'lane_deviation', 'stop_events', 'geofencing_violation',
                 'route_deviation_score', 'acceleration_variation',
                 'behavioral_consistency_index', 'anomalous_event', TARGET_COL]].copy()

context    = df[['trip_id', 'timestamp', 'latitude', 'longitude',
                 'steering_angle', 'heading', 'fuel_consumption',
                 'weather_conditions', 'road_type', 'traffic_condition']].copy()

# Merge on trip_id (inner join) — integration step
df_merged = pd.merge(telematics, context, on='trip_id', how='inner')
print(f"  → After integration merge: {df_merged.shape[0]:,} rows × {df_merged.shape[1]} columns")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 3: EDA — Shape, Dtypes, Statistical Summary
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 3] Exploratory Data Analysis (EDA)...")
print("\n  Dataset Info:")
print(f"  Shape: {df_merged.shape}")
print(f"\n  Statistical Summary (Numeric):")
print(df_merged.describe().round(3))
print(f"\n  Target Variable Distribution:")
print(df_merged[TARGET_COL].value_counts().rename({0: 'Normal Journey', 1: 'Route Anomaly'}))
print(f"\n  Route Anomaly %: {df_merged[TARGET_COL].mean() * 100:.2f}%")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 4: Handling Missing Values
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 4] Handling Missing Values...")
null_counts = df_merged.isnull().sum()
print(f"  → Missing values per column:\n{null_counts[null_counts >= 0].to_string()}")

numeric_cols  = df_merged.select_dtypes(include=[np.number]).columns.tolist()
categoric_cols = df_merged.select_dtypes(include=['object']).columns.tolist()

# Impute numeric with median (robust to outliers)
for col in numeric_cols:
    if df_merged[col].isnull().any():
        df_merged[col].fillna(df_merged[col].median(), inplace=True)
        print(f"  → Median imputed: {col}")

# Impute categorical with mode
for col in categoric_cols:
    if df_merged[col].isnull().any():
        df_merged[col].fillna(df_merged[col].mode()[0], inplace=True)
        print(f"  → Mode imputed: {col}")

print(f"  → Remaining nulls: {df_merged.isnull().sum().sum()}")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 5: Handling Outliers (IQR Method on key telemetry features)
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 5] Handling Outliers (IQR Capping)...")
outlier_cols = ['speed', 'trip_duration', 'trip_distance', 'rpm',
                'route_deviation_score', 'acceleration_variation']

for col in outlier_cols:
    Q1 = df_merged[col].quantile(0.25)
    Q3 = df_merged[col].quantile(0.75)
    IQR = Q3 - Q1
    lower = Q1 - 1.5 * IQR
    upper = Q3 + 1.5 * IQR
    outliers_before = ((df_merged[col] < lower) | (df_merged[col] > upper)).sum()
    df_merged[col] = df_merged[col].clip(lower, upper)
    print(f"  → {col}: {outliers_before} outliers capped [{lower:.2f}, {upper:.2f}]")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 6: Data Transformation — Log Transform on right-skewed features
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 6] Log Transformation on Skewed Features...")
skewed_cols = ['trip_duration', 'trip_distance', 'rpm', 'fuel_consumption']

for col in skewed_cols:
    skewness = df_merged[col].skew()
    if abs(skewness) > 0.5:
        df_merged[f'log_{col}'] = np.log1p(df_merged[col])
        print(f"  → log1p applied: {col} (skew={skewness:.3f})")
    else:
        print(f"  → Skipped (low skew): {col} (skew={skewness:.3f})")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 7: Feature Engineering — SafeCircle Safety Telemetry Indicators
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 7] Feature Engineering...")

# 7a. Speed Safety Band (Low/Normal/High risk speed zones)
df_merged['speed_risk_band'] = pd.cut(
    df_merged['speed'],
    bins=[-np.inf, 20, 60, 100, np.inf],
    labels=[0, 1, 2, 3]  # 0=Very Low, 1=Normal, 2=High, 3=Extreme
).astype(int)

# 7b. Braking Intensity (Composite brake harshness indicator)
df_merged['brake_intensity'] = df_merged['brake_usage'] * df_merged['acceleration'].abs()

# 7c. Deviation Severity (Normalized route deviation against distance)
df_merged['deviation_severity'] = (
    df_merged['route_deviation_score'] / (df_merged['trip_distance'] + 1e-9)
).clip(0, 10)

# 7d. Journey Risk Score (composite of multiple anomaly signals)
df_merged['journey_risk_score'] = (
    0.35 * df_merged['route_deviation_score'] +
    0.20 * df_merged['lane_deviation'] +
    0.20 * df_merged['acceleration_variation'] +
    0.15 * (1 - df_merged['behavioral_consistency_index']) +
    0.10 * df_merged['geofencing_violation']
).round(4)

# 7e. Night journey flag from timestamp
df_merged['timestamp'] = pd.to_datetime(df_merged['timestamp'])
df_merged['hour_of_day'] = df_merged['timestamp'].dt.hour
df_merged['is_night_journey'] = df_merged['hour_of_day'].apply(
    lambda h: 1 if h >= 22 or h < 5 else 0
)

# 7f. Idle/stop risk (stop events in proportion to trip distance)
df_merged['stop_to_distance_ratio'] = (
    df_merged['stop_events'] / (df_merged['trip_distance'] + 1e-9)
).clip(0, 5)

print("  → Engineered features:")
print("       speed_risk_band, brake_intensity, deviation_severity")
print("       journey_risk_score, is_night_journey, stop_to_distance_ratio")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 8: Encoding Categorical Variables
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 8] Encoding Categorical Variables...")

# One-Hot Encoding for multi-class categoricals
df_encoded = pd.get_dummies(
    df_merged,
    columns=['weather_conditions', 'road_type', 'traffic_condition'],
    drop_first=False,
    dtype=int
)
print(f"  → One-Hot encoded: weather_conditions, road_type, traffic_condition")
print(f"  → Dataset shape after encoding: {df_encoded.shape}")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 9: Feature Scaling (MinMaxScaler + StandardScaler)
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 9] Feature Scaling...")

# Select final ML feature set (drop IDs, raw timestamp, raw categoricals)
drop_cols = ['trip_id', 'driver_id', 'vehicle_id', 'timestamp',
             'latitude', 'longitude', TARGET_COL]
feature_cols = [c for c in df_encoded.columns if c not in drop_cols and
                df_encoded[c].dtype != 'object']

X = df_encoded[feature_cols].copy()
y = df_encoded[TARGET_COL].copy()

# MinMaxScaler on bounded features (0-1 range, good for spatial/ratio columns)
minmax_cols = ['speed', 'lane_deviation', 'route_deviation_score',
               'behavioral_consistency_index', 'journey_risk_score',
               'deviation_severity', 'stop_to_distance_ratio']
minmax_cols = [c for c in minmax_cols if c in X.columns]

mm_scaler = MinMaxScaler()
X[minmax_cols] = mm_scaler.fit_transform(X[minmax_cols])
print(f"  → MinMaxScaler applied: {minmax_cols}")

# StandardScaler on normally distributed features
std_cols = ['acceleration', 'rpm', 'brake_intensity',
            'acceleration_variation', 'trip_duration', 'trip_distance']
std_cols = [c for c in std_cols if c in X.columns]

std_scaler = StandardScaler()
X[std_cols] = std_scaler.fit_transform(X[std_cols])
print(f"  → StandardScaler applied: {std_cols}")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 10: Data Visualization (Saved to graphs/)
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 10] Generating Visualizations...")
sns.set_theme(style='darkgrid', palette='muted')
COLORS = ['#22C55E', '#EF4444', '#3B82F6', '#F59E0B', '#8B5CF6']

# Graph 1: Route Anomaly Distribution (Pie)
fig, ax = plt.subplots(figsize=(8, 6))
counts = df_merged[TARGET_COL].value_counts()
labels = ['Normal Journey', 'Route Anomaly / Threat']
ax.pie(counts, labels=labels, autopct='%1.1f%%', startangle=90,
       colors=[COLORS[0], COLORS[1]], wedgeprops=dict(edgecolor='white', linewidth=2))
ax.set_title('Route Anomaly Distribution\n(Kaggle DBRA24 — 120K Trips)', fontsize=14, fontweight='bold')
plt.tight_layout()
plt.savefig(f'{GRAPHS_DIR}/1_Route_Anomaly_Distribution.png', dpi=150)
plt.close()
print("  → Saved: 1_Route_Anomaly_Distribution.png")

# Graph 2: Route Deviation Score vs Anomaly (Box Plot)
fig, ax = plt.subplots(figsize=(9, 6))
plot_data = [
    df_merged[df_merged[TARGET_COL] == 0]['route_deviation_score'],
    df_merged[df_merged[TARGET_COL] == 1]['route_deviation_score']
]
bp = ax.boxplot(plot_data, labels=['Normal', 'Route Anomaly'],
                patch_artist=True, notch=True)
bp['boxes'][0].set_facecolor('#22C55E')
bp['boxes'][1].set_facecolor('#EF4444')
ax.set_title('Route Deviation Score vs Anomaly Classification', fontsize=13, fontweight='bold')
ax.set_ylabel('Route Deviation Score')
ax.set_xlabel('Journey Safety Status')
plt.tight_layout()
plt.savefig(f'{GRAPHS_DIR}/2_Deviation_Score_vs_Anomaly.png', dpi=150)
plt.close()
print("  → Saved: 2_Deviation_Score_vs_Anomaly.png")

# Graph 3: Correlation Heatmap of key telemetry features
fig, ax = plt.subplots(figsize=(12, 9))
corr_cols = ['speed', 'acceleration', 'trip_duration', 'trip_distance',
             'lane_deviation', 'route_deviation_score', 'stop_events',
             'brake_usage', 'journey_risk_score', TARGET_COL]
corr_cols = [c for c in corr_cols if c in df_merged.columns]
corr = df_merged[corr_cols].corr()
sns.heatmap(corr, annot=True, fmt='.2f', cmap='RdYlGn_r',
            linewidths=0.5, ax=ax, annot_kws={"size": 9})
ax.set_title('Correlation Heatmap — Telemetry Features vs Route Anomaly', fontsize=13, fontweight='bold')
plt.tight_layout()
plt.savefig(f'{GRAPHS_DIR}/3_Correlation_Heatmap.png', dpi=150)
plt.close()
print("  → Saved: 3_Correlation_Heatmap.png")

# Graph 4: Anomaly Rate by Road Type (Bar Chart)
fig, ax = plt.subplots(figsize=(9, 6))
road_anomaly = df_merged.groupby('road_type')[TARGET_COL].mean() * 100
road_anomaly.sort_values(ascending=False, inplace=True)
bars = ax.bar(road_anomaly.index, road_anomaly.values,
              color=[COLORS[i % len(COLORS)] for i in range(len(road_anomaly))],
              edgecolor='white', linewidth=1.5)
for bar, val in zip(bars, road_anomaly.values):
    ax.text(bar.get_x() + bar.get_width() / 2, bar.get_height() + 0.2,
            f'{val:.1f}%', ha='center', va='bottom', fontsize=11, fontweight='bold')
ax.set_title('Route Anomaly Rate by Road Type', fontsize=13, fontweight='bold')
ax.set_ylabel('Anomaly Rate (%)')
ax.set_xlabel('Road Type')
plt.tight_layout()
plt.savefig(f'{GRAPHS_DIR}/4_Anomaly_Rate_by_Road_Type.png', dpi=150)
plt.close()
print("  → Saved: 4_Anomaly_Rate_by_Road_Type.png")

# Graph 5: Speed Distribution (Normal vs Anomaly — KDE)
fig, ax = plt.subplots(figsize=(10, 6))
df_merged[df_merged[TARGET_COL] == 0]['speed'].plot.kde(
    ax=ax, color=COLORS[0], linewidth=2.5, label='Normal Journey')
df_merged[df_merged[TARGET_COL] == 1]['speed'].plot.kde(
    ax=ax, color=COLORS[1], linewidth=2.5, label='Route Anomaly')
ax.set_title('Speed Distribution: Normal vs Anomaly Journeys (KDE)', fontsize=13, fontweight='bold')
ax.set_xlabel('Speed (km/h)')
ax.set_ylabel('Density')
ax.legend(fontsize=12)
plt.tight_layout()
plt.savefig(f'{GRAPHS_DIR}/5_Speed_Distribution_KDE.png', dpi=150)
plt.close()
print("  → Saved: 5_Speed_Distribution_KDE.png")

# Graph 6: Journey Risk Score Histogram
fig, ax = plt.subplots(figsize=(10, 6))
df_merged[df_merged[TARGET_COL] == 0]['journey_risk_score'].hist(
    ax=ax, bins=50, alpha=0.7, color=COLORS[0], label='Normal', edgecolor='white')
df_merged[df_merged[TARGET_COL] == 1]['journey_risk_score'].hist(
    ax=ax, bins=50, alpha=0.7, color=COLORS[1], label='Anomaly', edgecolor='white')
ax.set_title('Journey Risk Score Distribution (Engineered Feature)', fontsize=13, fontweight='bold')
ax.set_xlabel('Journey Risk Score')
ax.set_ylabel('Trip Count')
ax.legend(fontsize=12)
plt.tight_layout()
plt.savefig(f'{GRAPHS_DIR}/6_Journey_Risk_Score_Histogram.png', dpi=150)
plt.close()
print("  → Saved: 6_Journey_Risk_Score_Histogram.png")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 11: Train-Test Split (80/20, stratified on target)
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 11] Train-Test Split (80/20 Stratified)...")
X_train, X_test, y_train, y_test = train_test_split(
    X, y,
    test_size=0.20,
    random_state=RANDOM_SEED,
    stratify=y
)
print(f"  → X_train: {X_train.shape}  |  X_test: {X_test.shape}")
print(f"  → y_train: {y_train.shape}  |  y_test: {y_test.shape}")
print(f"  → Anomaly % in train: {y_train.mean() * 100:.2f}%")
print(f"  → Anomaly % in test:  {y_test.mean() * 100:.2f}%")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 12: Save Output Files
# ─────────────────────────────────────────────────────────────────────────────
print("\n[STEP 12] Saving Output Files...")

# Save full processed dataset
processed_path = f"{OUTPUT_DIR}/processed_safecircle_dbra24.csv"
df_encoded.to_csv(processed_path, index=False)
print(f"  → Saved: {processed_path}  ({len(df_encoded):,} rows)")

# Save train/test splits
X_train.to_csv(f"{OUTPUT_DIR}/X_train_journey.csv", index=False)
X_test.to_csv(f"{OUTPUT_DIR}/X_test_journey.csv", index=False)
y_train.to_csv(f"{OUTPUT_DIR}/y_train_journey.csv", index=False)
y_test.to_csv(f"{OUTPUT_DIR}/y_test_journey.csv", index=False)
print(f"  → Saved: X_train_journey.csv, X_test_journey.csv")
print(f"  → Saved: y_train_journey.csv, y_test_journey.csv")

# Build and save Journey Anomaly Map (per road type, used by SafeCircle app)
anomaly_map = {}
for road in df_merged['road_type'].unique():
    subset = df_merged[df_merged['road_type'] == road]
    anomaly_map[road] = {
        "Avg_Deviation_Score": round(float(subset['route_deviation_score'].mean()), 4),
        "Avg_Speed_KMPH":      round(float(subset['speed'].mean()), 2),
        "Avg_Trip_Duration":   round(float(subset['trip_duration'].mean()), 2),
        "Avg_Stop_Events":     round(float(subset['stop_events'].mean()), 2),
        "Threat_Rate_Percent": round(float(subset[TARGET_COL].mean() * 100), 2),
        "Avg_Risk_Score":      round(float(subset['journey_risk_score'].mean()), 4),
    }

with open("journey_anomaly_map.json", "w") as f:
    json.dump(anomaly_map, f, indent=4)

# Update the asset copy too
import shutil
shutil.copy("journey_anomaly_map.json", "assets/data/journey_anomaly_map.json")
print("  → Saved: journey_anomaly_map.json + assets/data/journey_anomaly_map.json")

# ─────────────────────────────────────────────────────────────────────────────
# STEP 13: Summary Report
# ─────────────────────────────────────────────────────────────────────────────
print("\n" + "=" * 65)
print("   [STEP 13] FINAL SUMMARY REPORT")
print("=" * 65)
print(f"  Dataset Source   : Kaggle — DBRA24 (Driver Behavior & Route Anomaly)")
print(f"  Original Shape   : 120,000 rows × 26 columns")
print(f"  After Processing : {df_encoded.shape[0]:,} rows × {df_encoded.shape[1]} columns")
print(f"  Features Used    : {X.shape[1]} features")
print(f"  Target Variable  : route_anomaly (0=Normal, 1=Route Anomaly)")
print(f"  Class Balance    : {(y == 0).sum():,} Normal | {(y == 1).sum():,} Anomaly")
print(f"  Train Size       : {len(X_train):,} | Test Size: {len(X_test):,}")
print(f"\n  Operations Done  :")
print(f"    ✔ Data Loading & Collection")
print(f"    ✔ Data Integration (telematics + context merge on trip_id)")
print(f"    ✔ EDA (shape, describe, distribution)")
print(f"    ✔ Missing Value Imputation (median/mode)")
print(f"    ✔ Outlier Handling (IQR capping)")
print(f"    ✔ Log Transformation (trip_duration, trip_distance, rpm, fuel)")
print(f"    ✔ Feature Engineering (6 new safety telemetry features)")
print(f"    ✔ One-Hot Encoding (weather, road_type, traffic_condition)")
print(f"    ✔ MinMaxScaler + StandardScaler")
print(f"    ✔ 6 Graphs saved to graphs/")
print(f"    ✔ 80/20 Stratified Train-Test Split")
print(f"    ✔ Processed CSVs + journey_anomaly_map.json saved")
print(f"\n  Journey Anomaly Map (per road type):")
for road, stats in anomaly_map.items():
    print(f"    [{road}] Threat Rate: {stats['Threat_Rate_Percent']}% | "
          f"Avg Deviation: {stats['Avg_Deviation_Score']} | "
          f"Risk Score: {stats['Avg_Risk_Score']}")
print("\n  ✅ SafeCircle Safe Transit AI pipeline complete!")
print("=" * 65)
