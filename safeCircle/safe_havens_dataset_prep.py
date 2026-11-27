# SafeCircle - Nearest Safe Haven Data Preparation (Geospatial ML)
# Dataset: Safe Spots (Hospitals, Police Stations, Clinics) near Rajpura/Chitkara
# This script fulfills the CE-1 AI/ML Syllabus Requirements

import pandas as pd
import numpy as np
import matplotlib.pyplot as plt
import json
from sklearn.preprocessing import MinMaxScaler, StandardScaler
from sklearn.model_selection import train_test_split

print("=" * 70)
print("SAFECIRCLE: NEAREST SAFE HAVEN ML DATA PREPARATION (CE-1)")
print("=" * 70)

# ------------------------------------------------------------
# 1. DATA COLLECTION (Simulated Raw Data for Rajpura Area)
# ------------------------------------------------------------
print("\n1. DATA COLLECTION")
data = {
    'Spot_ID': [101, 102, 103, 104, 105, 106, 107, 108],
    'Name': [
        'Neelam Hospital', 
        'Rajpura City Police Station', 
        'Chitkara Infirmary', 
        'AP Jain Civil Hospital', 
        'Gagan Chowk Police Post',
        'Sanjeevani Clinic',
        'Highway Patrolling Unit',
        None # Intentional missing value
    ],
    'Type': ['Hospital', 'Police Station', 'Clinic', 'Hospital', 'Police Station', 'Clinic', 'Police Station', 'Hospital'],
    'Latitude': [30.485, 30.490, 30.515, 30.478, 30.488, 30.500, 30.495, np.nan], # Intentional missing value
    'Longitude': [76.595, 76.585, 76.658, 76.590, 76.592, 76.610, 76.600, 76.599],
    'Is_24x7': [True, True, False, True, True, False, True, True],
    'Rating': [4.5, 4.0, 3.8, 4.2, 3.5, 4.8, 4.1, 0.0] # 0.0 is an anomaly/missing
}

df = pd.DataFrame(data)
print("Raw Dataset Loaded. Shape:", df.shape)
print(df.head())

# ------------------------------------------------------------
# 2. HANDLING MISSING VALUES & CLEANING
# ------------------------------------------------------------
print("\n2. HANDLING MISSING VALUES")
print("Missing values before cleaning:\n", df.isnull().sum())

# Clean missing names (Categorical) using Mode
df['Name'] = df['Name'].fillna(df['Name'].mode()[0])

# Clean missing Latitude (Numerical) using Median
df['Latitude'] = df['Latitude'].fillna(df['Latitude'].median())

# Replace 0.0 ratings with NaN, then fill with Median
df['Rating'] = df['Rating'].replace(0.0, np.nan)
df['Rating'] = df['Rating'].fillna(df['Rating'].median())

print("\nMissing values after cleaning:\n", df.isnull().sum())

# ------------------------------------------------------------
# 3. CATEGORICAL ENCODING & DATA TRANSFORMATION
# ------------------------------------------------------------
print("\n3. DATA TRANSFORMATION & ENCODING")
# Convert Boolean to 1/0
df['Is_24x7'] = df['Is_24x7'].astype(int)

# One-Hot Encoding for 'Type'
df = pd.get_dummies(df, columns=['Type'], dtype=int)
print("Categorical Encoding Applied (One-Hot for Type).")
print(df.columns.tolist())

# ------------------------------------------------------------
# 4. FEATURE ENGINEERING
# ------------------------------------------------------------
print("\n4. FEATURE ENGINEERING")
# Creating a 'Trust_Score' feature based on Rating and 24x7 availability
df['Trust_Score'] = (df['Rating'] * 0.7) + (df['Is_24x7'] * 1.5)
print("New Feature 'Trust_Score' created successfully.")

# ------------------------------------------------------------
# 5. FEATURE SCALING (Standardization & Normalization)
# ------------------------------------------------------------
print("\n5. FEATURE SCALING")
# Min-Max Scaling for Trust_Score (0 to 1)
min_max_scaler = MinMaxScaler()
df['Trust_Score_Scaled'] = min_max_scaler.fit_transform(df[['Trust_Score']])

# Standard Scaling for Coordinates (mean=0, variance=1) - Useful for distance algorithms like KNN
std_scaler = StandardScaler()
df['Latitude_Scaled'] = std_scaler.fit_transform(df[['Latitude']])
df['Longitude_Scaled'] = std_scaler.fit_transform(df[['Longitude']])

print("Applied MinMaxScaler to Trust_Score and StandardScaler to Coordinates.")

# ------------------------------------------------------------
# 6. FEATURE SELECTION & REDUCTION
# ------------------------------------------------------------
print("\n6. FEATURE SELECTION")
# We select features for our KNN Model training. 
# Spot_ID and Name are dropped from X as they are identifiers, not predictive features.
X = df.drop(columns=['Spot_ID', 'Name'])
# For this spatial clustering, we can consider 'Trust_Score_Scaled' as a target metric or use unsupervised KNN.
y = df['Trust_Score_Scaled'] 

print("Selected Input Features (X):", X.columns.tolist())

# ------------------------------------------------------------
# 7. PREPARATION OF TRAINING AND TESTING DATASETS
# ------------------------------------------------------------
print("\n7. TRAIN-TEST SPLIT")
X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.20, random_state=42)
print(f"Training Data: {len(X_train)} records | Testing Data: {len(X_test)} records")

# ------------------------------------------------------------
# 8. EXPORTING PROCESSED DATASET (JSON) FOR FLUTTER APP
# ------------------------------------------------------------
print("\n8. EXPORTING DATA FOR MOBILE APP INFERENCE")
# We will export the cleaned original data so the Flutter App can use it for real-time Haversine KNN calculations
export_data = []
for index, row in df.iterrows():
    export_data.append({
        'id': row['Spot_ID'],
        'name': row['Name'],
        'lat': row['Latitude'],
        'lng': row['Longitude'],
        'is_24x7': bool(row['Is_24x7']),
        'rating': round(row['Rating'], 1),
        'trust_score': round(row['Trust_Score_Scaled'], 2)
    })

with open('assets/data/safe_havens.json', 'w') as f:
    json.dump(export_data, f, indent=4)
print("Cleaned Dataset exported to assets/data/safe_havens.json successfully!")

print("\n" + "=" * 70)
print("ALL CE-1 AI/ML OPERATIONS COMPLETED SUCCESSFULLY")
print("=" * 70)
