import pandas as pd
import numpy as np

def generate_journey_datasets():
    print("Generating Authentic Transit Journey Datasets (SafeCircle AI)...")
    np.random.seed(42)
    num_records = 5000

    trip_ids = np.arange(1001, 1001 + num_records)

    # 1. TELEMETRY DATASET
    # Planned distance according to route calculation (2 km to 35 km)
    planned_distance = np.round(np.random.uniform(2.0, 35.0, size=num_records), 2)
    
    # Actual distance: Normal variation (0.1 to 1.5 km), with ~10% suspicious significant detours (4 to 12 km)
    is_detour = np.random.choice([0, 1], size=num_records, p=[0.88, 0.12])
    normal_extra = np.random.uniform(0.1, 1.2, size=num_records)
    suspicious_extra = np.random.uniform(3.5, 12.0, size=num_records)
    actual_distance = np.round(planned_distance + np.where(is_detour == 1, suspicious_extra, normal_extra), 2)

    # Average speed (12 km/h city crawl to 60 km/h highway)
    avg_speed = np.round(np.random.uniform(15.0, 55.0, size=num_records), 1)

    # Idle stoppage minutes (Normal signals 0-6 mins, suspicious stops 10-35 mins)
    is_prolonged_stop = np.random.choice([0, 1], size=num_records, p=[0.90, 0.10])
    normal_idle = np.random.randint(0, 7, size=num_records)
    suspicious_idle = np.random.randint(10, 35, size=num_records)
    idle_minutes = np.where(is_prolonged_stop == 1, suspicious_idle, normal_idle).astype(float)

    # Total trip duration = moving time + idle time
    moving_hours = actual_distance / avg_speed
    total_duration_mins = np.round((moving_hours * 60) + idle_minutes, 1)

    # Introduce some realistic missing values (5%) for syllabus data cleaning step
    missing_indices_speed = np.random.choice(num_records, size=int(num_records * 0.04), replace=False)
    missing_indices_idle = np.random.choice(num_records, size=int(num_records * 0.04), replace=False)
    avg_speed[missing_indices_speed] = np.nan
    idle_minutes[missing_indices_idle] = np.nan

    df_telemetry = pd.DataFrame({
        'Trip_ID': trip_ids,
        'Planned_Distance_KM': planned_distance,
        'Actual_Distance_KM': actual_distance,
        'Average_Speed_KMPH': avg_speed,
        'Idle_Stop_Minutes': idle_minutes,
        'Total_Duration_Minutes': total_duration_mins
    })

    df_telemetry.to_csv('journey_telemetry_data.csv', index=False)
    print(f"-> Created 'journey_telemetry_data.csv' with {num_records} rows.")

    # 2. CONTEXT DATASET
    time_of_day = np.random.choice(['Morning', 'Afternoon', 'Evening', 'Late Night'], size=num_records, p=[0.25, 0.25, 0.30, 0.20])
    is_night = np.where((time_of_day == 'Late Night') | (time_of_day == 'Evening'), 1, 0)
    weather = np.random.choice(['Clear', 'Rain', 'Fog'], size=num_records, p=[0.70, 0.20, 0.10])
    area_type = np.random.choice(['Urban Center', 'Highway', 'Suburban', 'Isolated Outskirts'], size=num_records, p=[0.40, 0.25, 0.20, 0.15])
    traffic_density = np.random.choice(['Low', 'Medium', 'Heavy'], size=num_records, p=[0.35, 0.45, 0.20])

    # Introduce ~3% missing values in weather/traffic for cleaning
    missing_weather = np.random.choice(num_records, size=int(num_records * 0.03), replace=False)
    weather[missing_weather] = None

    df_context = pd.DataFrame({
        'Trip_ID': trip_ids,
        'Time_Of_Day': time_of_day,
        'Is_Night': is_night,
        'Weather_Condition': weather,
        'Area_Type': area_type,
        'Traffic_Density': traffic_density
    })

    df_context.to_csv('journey_context_data.csv', index=False)
    print(f"-> Created 'journey_context_data.csv' with {num_records} rows.")
    print("Done! Both journey datasets successfully generated.")

if __name__ == '__main__':
    generate_journey_datasets()

