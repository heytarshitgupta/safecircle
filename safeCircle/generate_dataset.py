import pandas as pd
import numpy as np

def generate_datasets():
    print("Generating large datasets...")
    np.random.seed(42)
    num_records = 5000

    # 1. Main Dataset
    location_ids = np.arange(1, num_records + 1)
    area_types = np.random.choice(['Residential', 'Commercial', 'Industrial', 'Park'], size=num_records)
    lighting_levels = np.random.randint(1, 11, size=num_records).astype(float)

    # Introduce some missing values (5%)
    missing_indices = np.random.choice(num_records, size=int(num_records * 0.05), replace=False)
    lighting_levels[missing_indices] = np.nan

    past_incidents = np.random.randint(0, 50, size=num_records)
    crowd_density = np.random.randint(5, 500, size=num_records)

    # Simple logic for risk labels to make data somewhat realistic
    risk_labels = []
    for i in range(num_records):
        light = lighting_levels[i] if not np.isnan(lighting_levels[i]) else 5
        risk_score = (past_incidents[i] * 2) + ((10 - light) * 3)
        if risk_score > 60:
            risk_labels.append('High')
        elif risk_score > 30:
            risk_labels.append('Medium')
        else:
            risk_labels.append('Low')

    df_main = pd.DataFrame({
        'Location_ID': location_ids,
        'Area_Type': area_types,
        'Lighting_Level': lighting_levels,
        'Past_Incidents': past_incidents,
        'Crowd_Density': crowd_density,
        'Risk_Label': risk_labels
    })
    df_main.to_csv('safety_main_data.csv', index=False)
    print(f"-> Created 'safety_main_data.csv' with {num_records} rows.")

    # 2. Weather Dataset (for Data Integration step)
    is_raining = np.random.choice([0, 1], size=num_records, p=[0.7, 0.3])
    df_weather = pd.DataFrame({
        'Location_ID': location_ids,
        'Is_Raining': is_raining
    })
    df_weather.to_csv('weather_context_data.csv', index=False)
    print(f"-> Created 'weather_context_data.csv' with {num_records} rows.")

if __name__ == "__main__":
    generate_datasets()
