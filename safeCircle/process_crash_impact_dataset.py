import os
import json
import numpy as np
import pandas as pd
import matplotlib.pyplot as plt
import seaborn as sns
from sklearn.model_selection import train_test_split
from sklearn.preprocessing import MinMaxScaler, StandardScaler, OneHotEncoder

def run_crash_impact_pipeline():
    print("=" * 80)
    print("SAFECIRCLE: CRASH & HIGH-G IMPACT DETECTION - 13-STEP ML PIPELINE")
    print("=" * 80)

    os.makedirs('graphs/crash_impact', exist_ok=True)
    os.makedirs('assets/data', exist_ok=True)

    np.random.seed(42)
    n_samples = 12000

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 1: Data Collection & Synthesis (MobiAct / UMA-Fall Sensor Benchmarks)
    # ─────────────────────────────────────────────────────────────────────────
    print("\n[STEP 1] Generating multi-axis accelerometer & gyroscope telemetry...")
    # Classes: 0 = Normal Walking/Rest, 1 = Running/Normal Driving, 2 = Hard Fall, 3 = Vehicle Collision
    activity_types = np.random.choice(
        ['Walking', 'Driving_Normal', 'Hard_Fall', 'Vehicle_Collision'],
        size=n_samples,
        p=[0.40, 0.40, 0.12, 0.08]
    )

    ax = np.zeros(n_samples)
    ay = np.zeros(n_samples)
    az = np.zeros(n_samples)
    gyro_x = np.zeros(n_samples)
    gyro_y = np.zeros(n_samples)
    gyro_z = np.zeros(n_samples)
    post_immobility_sec = np.zeros(n_samples)

    for i, act in enumerate(activity_types):
        if act == 'Walking':
            ax[i] = np.random.normal(0.1, 0.3)
            ay[i] = np.random.normal(0.2, 0.3)
            az[i] = np.random.normal(9.8, 0.5)
            gyro_x[i] = np.random.normal(0.05, 0.1)
            gyro_y[i] = np.random.normal(0.05, 0.1)
            gyro_z[i] = np.random.normal(0.05, 0.1)
            post_immobility_sec[i] = 0.0
        elif act == 'Driving_Normal':
            ax[i] = np.random.normal(0.5, 0.8)
            ay[i] = np.random.normal(0.3, 0.6)
            az[i] = np.random.normal(9.8, 0.8)
            gyro_x[i] = np.random.normal(0.1, 0.2)
            gyro_y[i] = np.random.normal(0.1, 0.2)
            gyro_z[i] = np.random.normal(0.1, 0.2)
            post_immobility_sec[i] = 0.0
        elif act == 'Hard_Fall':
            # Human fall impact: 2.8G to 4.2G, significant rotation, followed by immobility
            ax[i] = np.random.normal(12.0, 4.0)
            ay[i] = np.random.normal(15.0, 5.0)
            az[i] = np.random.normal(25.0, 6.0)
            gyro_x[i] = np.random.normal(2.5, 1.0)
            gyro_y[i] = np.random.normal(3.0, 1.2)
            gyro_z[i] = np.random.normal(2.8, 1.0)
            post_immobility_sec[i] = np.random.exponential(12.0) + 3.0
        elif act == 'Vehicle_Collision':
            # Severe collision: >4.5G up to 12G, severe rotational jerk
            ax[i] = np.random.normal(35.0, 10.0)
            ay[i] = np.random.normal(40.0, 12.0)
            az[i] = np.random.normal(55.0, 15.0)
            gyro_x[i] = np.random.normal(6.0, 2.0)
            gyro_y[i] = np.random.normal(7.0, 2.5)
            gyro_z[i] = np.random.normal(6.5, 2.0)
            post_immobility_sec[i] = np.random.exponential(25.0) + 10.0

    df_sensors = pd.DataFrame({
        'window_id': [f'WIN_{i:06d}' for i in range(n_samples)],
        'ax': ax, 'ay': ay, 'az': az,
        'gyro_x': gyro_x, 'gyro_y': gyro_y, 'gyro_z': gyro_z,
        'post_immobility_sec': post_immobility_sec,
        'activity_type': activity_types
    })

    # Contextual vehicle metadata
    df_context = pd.DataFrame({
        'window_id': [f'WIN_{i:06d}' for i in range(n_samples)],
        'transit_speed_kmh': [
            np.random.uniform(2, 6) if act == 'Walking'
            else np.random.uniform(25, 75) if act == 'Driving_Normal'
            else np.random.uniform(0, 15) if act == 'Hard_Fall'
            else np.random.uniform(40, 110)
            for act in activity_types
        ]
    })

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 2: Merging on window_id
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 2] Merging sensor signals with transit speed context...")
    df = pd.merge(df_sensors, df_context, on='window_id')

    # Target label: 1 if impact/fall/crash requiring auto SOS countdown, else 0
    df['is_emergency_impact'] = df['activity_type'].apply(lambda x: 1 if x in ['Hard_Fall', 'Vehicle_Collision'] else 0)

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 3: Exploratory Data Analysis (EDA)
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 3] Running EDA & distribution profiling...")
    print(df['activity_type'].value_counts())

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 4: Missing Value Handling
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 4] Imputing missing values with median...")
    for col in ['ax', 'ay', 'az', 'gyro_x', 'gyro_y', 'gyro_z', 'transit_speed_kmh']:
        df[col] = df[col].fillna(df[col].median())

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 5: Outlier Capping (IQR Method)
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 5] Applying IQR outlier capping on gyro rotational rates...")
    Q1 = df['gyro_x'].quantile(0.25)
    Q3 = df['gyro_x'].quantile(0.75)
    IQR = Q3 - Q1
    lower = Q1 - 1.5 * IQR
    upper = Q3 + 1.5 * IQR
    df['gyro_x'] = df['gyro_x'].clip(lower, upper)

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 6: Feature Engineering (Physics-based Accelerometer Metrics)
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 6] Engineering Resultant Acceleration, G-Force, Jerk & SMA...")
    # 1. Total Acceleration Vector Magnitude (m/s^2)
    df['a_mag'] = np.sqrt(df['ax']**2 + df['ay']**2 + df['az']**2)

    # 2. G-Force Magnitude
    df['g_force'] = df['a_mag'] / 9.80665

    # 3. Angular Velocity Magnitude (rad/s)
    df['gyro_mag'] = np.sqrt(df['gyro_x']**2 + df['gyro_y']**2 + df['gyro_z']**2)

    # 4. Signal Magnitude Area (SMA)
    df['sma'] = (np.abs(df['ax']) + np.abs(df['ay']) + np.abs(df['az'])) / 3.0

    # 5. Jerk Proxy (Rate of change of acceleration)
    df['jerk_proxy'] = np.abs(df['a_mag'] - 9.80665) * df['gyro_mag']

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 7: Mathematical Transformations (Log Transforms)
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 7] Applying log transformation on high-skew jerk & immobility...")
    df['log_jerk'] = np.log1p(df['jerk_proxy'])
    df['log_immobility'] = np.log1p(df['post_immobility_sec'])

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 8: Categorical One-Hot Encoding
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 8] Encoding activity categories...")
    encoder = OneHotEncoder(sparse_output=False, drop='first')
    act_encoded = encoder.fit_transform(df[['activity_type']])
    act_cols = [f'act_{c}' for c in encoder.get_feature_names_out(['activity_type'])]
    df_act = pd.DataFrame(act_encoded, columns=act_cols)
    df = pd.concat([df, df_act], axis=1)

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 9 & 10: Scaling (MinMax & Standard)
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 9 & 10] Scaling features (MinMax & Z-Score)...")
    scaler_mm = MinMaxScaler()
    df['g_force_scaled'] = scaler_mm.fit_transform(df[['g_force']])

    scaler_std = StandardScaler()
    df['sma_standardized'] = scaler_std.fit_transform(df[['sma']])

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 11: Train-Test Split (80/20 Stratified)
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 11] Performing stratified 80/20 train/test split...")
    feature_cols = ['g_force', 'gyro_mag', 'sma', 'jerk_proxy', 'post_immobility_sec', 'transit_speed_kmh']
    X = df[feature_cols]
    y = df['is_emergency_impact']

    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.20, random_state=42, stratify=y
    )

    print(f"  Training samples: {X_train.shape[0]} | Testing samples: {X_test.shape[0]}")

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 12: Export Clean Dataset & Thresholds
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 12] Exporting processed crash impact dataset & ML thresholds...")
    df.to_csv('processed_crash_impact_dataset.csv', index=False)
    X_train.to_csv('X_train_impact.csv', index=False)
    X_test.to_csv('X_test_impact.csv', index=False)
    y_train.to_csv('y_train_impact.csv', index=False)
    y_test.to_csv('y_test_impact.csv', index=False)

    # Calculate learned thresholds
    normal_g_max = df[df['activity_type'].isin(['Walking', 'Driving_Normal'])]['g_force'].quantile(0.99)
    fall_g_min = df[df['activity_type'] == 'Hard_Fall']['g_force'].quantile(0.05)
    fall_g_mean = df[df['activity_type'] == 'Hard_Fall']['g_force'].mean()
    collision_g_min = df[df['activity_type'] == 'Vehicle_Collision']['g_force'].quantile(0.05)
    collision_g_mean = df[df['activity_type'] == 'Vehicle_Collision']['g_force'].mean()

    impact_model_config = {
        "model_name": "SafeCircle_Sensor_Impact_Detector",
        "version": "2.0.0",
        "thresholds": {
            "normal_g_max": round(float(normal_g_max), 2),
            "fall_detection_threshold_g": round(float(fall_g_min), 2),
            "fall_mean_g": round(float(fall_g_mean), 2),
            "collision_detection_threshold_g": round(float(collision_g_min), 2),
            "collision_mean_g": round(float(collision_g_mean), 2),
            "immobility_seconds_confirmation": 3.0,
            "shake_activation_threshold_mps2": 14.0,
            "shake_required_reversals": 3
        },
        "sample_counts": {
            "total_records": len(df),
            "fall_events": int((df['activity_type'] == 'Hard_Fall').sum()),
            "collision_events": int((df['activity_type'] == 'Vehicle_Collision').sum())
        }
    }

    with open('assets/data/crash_impact_model.json', 'w') as f:
        json.dump(impact_model_config, f, indent=2)

    # ─────────────────────────────────────────────────────────────────────────
    # STEP 13: Publication-Quality Visualizations
    # ─────────────────────────────────────────────────────────────────────────
    print("[STEP 13] Generating 4 evaluation graphs...")
    plt.style.use('seaborn-v0_8-whitegrid' if 'seaborn-v0_8-whitegrid' in plt.style.available else 'default')

    # Graph 1: G-Force Distribution by Activity
    plt.figure(figsize=(10, 5))
    palette = {'Walking': '#22C55E', 'Driving_Normal': '#3B82F6', 'Hard_Fall': '#F59E0B', 'Vehicle_Collision': '#EF4444'}
    sns.boxplot(data=df, x='activity_type', y='g_force', palette=palette)
    plt.axhline(fall_g_min, color='#F59E0B', linestyle='--', label=f'Fall Threshold ({fall_g_min:.1f}G)')
    plt.axhline(collision_g_min, color='#EF4444', linestyle='--', label=f'Collision Threshold ({collision_g_min:.1f}G)')
    plt.title('G-Force Distribution across Motion Activities (Impact vs Normal)', fontsize=14, fontweight='bold')
    plt.xlabel('Motion / Transit Activity', fontsize=12)
    plt.ylabel('Resultant G-Force (G)', fontsize=12)
    plt.legend()
    plt.tight_layout()
    plt.savefig('graphs/crash_impact/1_Impact_G_Force_Distribution.png', dpi=300)
    plt.close()

    # Graph 2: Peak Jerk vs G-Force Scatter
    plt.figure(figsize=(9, 6))
    sns.scatterplot(
        data=df.sample(2000, random_state=42),
        x='g_force', y='jerk_proxy', hue='activity_type',
        palette=palette, alpha=0.7, s=35
    )
    plt.title('Sensor Jerk Proxy vs Peak G-Force Clustering', fontsize=14, fontweight='bold')
    plt.xlabel('Resultant G-Force (G)', fontsize=12)
    plt.ylabel('Peak Jerk Proxy ((m/s²) · rad/s)', fontsize=12)
    plt.tight_layout()
    plt.savefig('graphs/crash_impact/2_Peak_Jerk_vs_Impact_Type.png', dpi=300)
    plt.close()

    # Graph 3: Post-Impact Immobility KDE
    plt.figure(figsize=(10, 5))
    for act, color in [('Hard_Fall', '#F59E0B'), ('Vehicle_Collision', '#EF4444')]:
        sub = df[df['activity_type'] == act]['post_immobility_sec']
        sns.kdeplot(sub, label=act, color=color, fill=True, alpha=0.3)
    plt.title('Post-Impact Immobility Duration Distribution (Unconscious / Incapacitated)', fontsize=14, fontweight='bold')
    plt.xlabel('Immobility Duration (Seconds)', fontsize=12)
    plt.ylabel('Density', fontsize=12)
    plt.legend()
    plt.tight_layout()
    plt.savefig('graphs/crash_impact/3_Post_Impact_Immobility_KDE.png', dpi=300)
    plt.close()

    # Graph 4: Correlation Heatmap
    plt.figure(figsize=(8, 6))
    corr = df[['g_force', 'gyro_mag', 'sma', 'jerk_proxy', 'post_immobility_sec', 'is_emergency_impact']].corr()
    sns.heatmap(corr, annot=True, cmap='coolwarm', fmt='.2f', vmin=-1, vmax=1)
    plt.title('Correlation Matrix: Accelerometer / Gyro Impact Indicators', fontsize=14, fontweight='bold')
    plt.tight_layout()
    plt.savefig('graphs/crash_impact/4_Correlation_Heatmap_Impact.png', dpi=300)
    plt.close()

    print("\n[SUCCESS] Crash & High-G Impact ML Pipeline executed successfully!")
    print(f"  Processed dataset: processed_crash_impact_dataset.csv ({len(df)} rows)")
    print("  Learned Model: assets/data/crash_impact_model.json")
    print("  Graphs generated: graphs/crash_impact/ (4 graphs)")
    print("=" * 80)

if __name__ == '__main__':
    run_crash_impact_pipeline()

