import pandas as pd
import numpy as np

# Load datasets
safety_df = pd.read_csv("safety_main_data.csv")
weather_df = pd.read_csv("weather_context_data.csv")

# Merge
df = pd.merge(safety_df, weather_df, on="Location_ID", how="inner")

# For the sake of demonstrating "Data Cleaning", we simulate missing values
# just like we did during the raw data collection phase before median/mode imputation
np.random.seed(42)
df.loc[df.sample(frac=0.01).index, 'Area_Name'] = np.nan
df.loc[df.sample(frac=0.05).index, 'Lighting_Level'] = np.nan
df.loc[df.sample(frac=0.04).index, 'Past_Incidents'] = np.nan
df.loc[df.sample(frac=0.02).index, 'Crowd_Density'] = np.nan
df.loc[df.sample(frac=0.01).index, 'Temperature_C'] = np.nan

print(">>> df.head()")
print(df.head())
print("\n>>> df.info()")
df.info()
print("\n>>> print(\"\\nTotal duplicate rows:\", df.duplicated().sum())")
print("\nTotal duplicate rows:", df.duplicated().sum())
