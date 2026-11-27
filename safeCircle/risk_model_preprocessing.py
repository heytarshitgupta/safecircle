import pandas as pd
import numpy as np
from sklearn.preprocessing import MinMaxScaler, StandardScaler
from sklearn.model_selection import train_test_split
import matplotlib.pyplot as plt

def main():
    print("--- Safe Route Risk Predictor: Data Pre-processing Pipeline ---\n")

    # ---------------------------------------------------------
    # 1. Data Collection (Simulated)
    # We create a mock dataset relevant to the SafeCircle app
    # ---------------------------------------------------------
    print("1. Data Collection...")
    data = {
        'Location_ID': [101, 102, 103, 104, 105, 106, 107, 108],
        'Area_Type': ['Residential', 'Commercial', 'Industrial', 'Residential', 'Commercial', 'Industrial', 'Residential', 'Park'],
        'Lighting_Level': [8, 9, 3, np.nan, 7, 2, 8, np.nan], # Out of 10
        'Past_Incidents': [2, 1, 15, 3, 5, 20, 1, 8],
        'Crowd_Density': [50, 200, 10, 40, 150, 5, 60, 15], # People per sq km
        'Risk_Label': ['Low', 'Low', 'High', 'Medium', 'Medium', 'High', 'Low', 'Medium']
    }
    df_main = pd.DataFrame(data)
    
    # ---------------------------------------------------------
    # 2. Data Integration
    # Combining data from different sources. E.g., adding weather data
    # ---------------------------------------------------------
    print("2. Data Integration...")
    weather_data = {
        'Location_ID': [101, 102, 103, 104, 105, 106, 107, 108],
        'Is_Raining': [0, 0, 1, 1, 0, 1, 0, 0]
    }
    df_weather = pd.DataFrame(weather_data)
    # Merge datasets on Location_ID
    df = pd.merge(df_main, df_weather, on='Location_ID')
    print("Merged Dataset Head:\n", df.head(3), "\n")

    # ---------------------------------------------------------
    # 3. Data Cleaning & Handling Missing Values
    # Filling missing Lighting_Level values with the median
    # ---------------------------------------------------------
    print("3. Handling Missing Values...")
    median_light = df['Lighting_Level'].median()
    df['Lighting_Level'] = df['Lighting_Level'].fillna(median_light)
    print("Missing values after cleaning:\n", df.isnull().sum(), "\n")

    # ---------------------------------------------------------
    # 4. Data Transformation
    # Converting target categorical labels into numerical values
    # ---------------------------------------------------------
    print("4. Data Transformation...")
    risk_mapping = {'Low': 0, 'Medium': 1, 'High': 2}
    df['Risk_Target'] = df['Risk_Label'].map(risk_mapping)
    
    # ---------------------------------------------------------
    # 5. Feature Engineering
    # Creating a new feature 'Vulnerability_Score' combining low light and rain
    # ---------------------------------------------------------
    print("5. Feature Engineering...")
    df['Vulnerability_Score'] = (10 - df['Lighting_Level']) + (df['Is_Raining'] * 2)

    # ---------------------------------------------------------
    # 6. Feature Extraction (Encoding)
    # Converting categorical 'Area_Type' into numerical dummy variables (One-Hot Encoding)
    # ---------------------------------------------------------
    print("6. Feature Extraction...")
    df = pd.get_dummies(df, columns=['Area_Type'], drop_first=True)

    # ---------------------------------------------------------
    # 7. Data Reduction
    # Dropping columns that are no longer needed for training
    # ---------------------------------------------------------
    print("7. Data Reduction...")
    # Drop 'Location_ID' (just an identifier) and original 'Risk_Label'
    df = df.drop(columns=['Location_ID', 'Risk_Label'])

    # ---------------------------------------------------------
    # 8. Feature Selection
    # (Simulated basic selection: choosing final columns for our model)
    # ---------------------------------------------------------
    print("8. Feature Selection...")
    features = ['Lighting_Level', 'Past_Incidents', 'Crowd_Density', 'Is_Raining', 'Vulnerability_Score', 'Area_Type_Industrial', 'Area_Type_Park', 'Area_Type_Residential']
    X = df[features]
    y = df['Risk_Target']

    # ---------------------------------------------------------
    # 9. Feature Scaling
    # Normalization (Min-Max) for Crowd Density (bound 0 to 1)
    # Standardization (Z-score) for Past Incidents (mean 0, std 1)
    # ---------------------------------------------------------
    print("9. Feature Scaling...")
    min_max_scaler = MinMaxScaler()
    standard_scaler = StandardScaler()

    # Apply Normalization
    X.loc[:, 'Crowd_Density'] = min_max_scaler.fit_transform(X[['Crowd_Density']])
    # Apply Standardization
    X.loc[:, 'Past_Incidents'] = standard_scaler.fit_transform(X[['Past_Incidents']])
    
    print("Scaled Features (Head):\n", X[['Crowd_Density', 'Past_Incidents']].head(3), "\n")

    # ---------------------------------------------------------
    # 10. Preparation of Training and Testing Datasets
    # Splitting the data 80% Training, 20% Testing
    # ---------------------------------------------------------
    print("10. Train/Test Split...")
    X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.2, random_state=42)

    print(f"Training Data Shape: X={X_train.shape}, y={y_train.shape}")
    print(f"Testing Data Shape: X={X_test.shape}, y={y_test.shape}")
    print("\n--- Pipeline Complete! ---")

if __name__ == "__main__":
    main()
