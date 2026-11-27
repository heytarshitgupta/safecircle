---
title: "Continuous Evaluation-1: AI/ML Project Data Preparation"
author: "SafeCircle Team"
date: "2024"
---

# Project: SafeCircle - AI-Powered Personal Safety & Risk Evaluation System

## 1. Project Title & Project Overview
**Project Title:** SafeCircle - AI-Powered Personal Safety & Risk Evaluation System  
**Project Overview:** SafeCircle is an intelligent mobile application designed to evaluate the safety of geographical locations in real-time. By utilizing Machine Learning algorithms, it analyzes live location data against multiple dynamic factors—such as past incidents, lighting conditions, crowd density, and real-time weather—to classify an area's risk level. The platform enables users to share live risk statuses with their designated "Family Circles" for enhanced personal security.

## 2. Problem Statement
When traveling through unfamiliar or unpredictable routes, individuals often lack real-time awareness of the safety risks associated with their surroundings. Traditional maps provide navigation but fail to contextually assess personal safety based on time-sensitive environmental factors (e.g., poor lighting during heavy rain). SafeCircle utilizes AI/ML to proactively address this by assigning a dynamic risk label (Safe, Caution, High Alert) to any location, allowing users to make informed decisions and instantly alert emergency contacts if high-risk zones are detected.

## 3. Objectives
1. **Data Integration:** To collect and integrate area-specific safety metrics (lighting, crime rates, crowd density) with real-time weather context (temperature, humidity, rain).
2. **Data Pre-processing:** To clean, encode, and scale raw, unstructured data to make it suitable for machine learning models.
3. **Feature Engineering:** To create a weighted mathematical feature (`Weather_Adjusted_Risk_Score`) that accurately correlates environmental conditions with safety risks.
4. **Predictive Modeling Preparation:** To structure independent features ($X$) and dependent target labels ($y$) into optimized training and testing subsets for classification models.

## 4. Dataset Collection & Description
**Source & File Format:** 
Data was simulated and aggregated into Tab-Separated Values (TSV) files (`safety_main_data.csv` and `weather_context_data.csv`) encompassing records for Rajpura and Chitkara University areas. 

**Features & Data Types:**
* `Location_ID` (String): Unique identifier for the geographic zone.
* `Area_Name` (Categorical String): The specific name of the location.
* `Past_Incidents` (Integer): Number of crimes or accidents reported historically.
* `Lighting_Level` (Integer): Scale of 1 to 10 indicating brightness.
* `Crowd_Density` (Integer): Approximate count of people in the area.
* `Temperature_C` & `Humidity_Percent` (Float/Integer): Meteorological data.
* `Is_Raining` (Boolean): True if it is currently raining.
* `Risk_Label` (Categorical String): Ground truth safety label ('Low', 'Medium', 'High').

## 5. Data Cleaning
The raw datasets were integrated using a common key (`Location_ID`) via an `inner` join. 
During cleaning, logical inconsistencies were addressed. For example, specific columns like `Lighting_Level` and `Crowd_Density` containing `0` values were replaced with `NaN`, as a lighting level of absolute 0 is invalid for our scale and represents missing data rather than a true metric.

## 6. Missing Values
Missing values (NaNs) were identified using `.isnull().sum()` and systematically handled without discarding crucial records:
* **Numerical Features** (`Lighting_Level`, `Past_Incidents`, `Crowd_Density`, `Temperature_C`, `Humidity_Percent`): Treated by imputing the **Median** value of the respective columns to avoid the influence of outliers.
* **Categorical Features** (`Area_Name`, `Weather_Condition`, `Is_Raining`): Treated by imputing the **Mode** (most frequent occurrence) to maintain categorical consistency.

## 7. Categorical Data Encoding
Machine learning algorithms require numerical input. The following encoding techniques were applied:
* **Label Encoding:** The target variable `Risk_Label` was mapped from text to integers (`Low` $\rightarrow 0$, `Medium` $\rightarrow 1$, `High` $\rightarrow 2$). Boolean values (`True`/`False`) for `Is_Raining` were directly mapped to `1` and `0`.
* **One-Hot Encoding:** Applied to nominal categorical variables (`Area_Type` and `Weather_Condition`) using `pd.get_dummies()`. This transformed them into separate binary columns, preventing the model from assuming a false ordinal relationship between unrelated weather states.

## 8. Exploratory Data Analysis & Visualization
Using `matplotlib`, key visualizations were plotted to understand the data distribution:
1. **Risk Label Distribution (Bar Chart):** Displayed the frequency of each risk category (0, 1, 2) across all locations, helping to identify if the dataset suffers from severe class imbalance.
2. **Weather-Adjusted Risk Score (Histogram):** Illustrated the normal distribution of our engineered risk scores across a continuous scale, verifying that most locations fall into moderate safety zones with fewer extremes on the "High Risk" tail.

## 9. Feature Selection/Engineering
**Feature Engineering:** A composite feature, `Weather_Adjusted_Risk_Score`, was engineered mathematically by heavily weighting poor lighting, high past incidents, crowd density factors, and rain status. 
**Feature Selection & Reduction:** Identifier columns (`Location_ID`, `Area_Name`) and textual descriptive columns (`Safety_Status`) were dropped to prevent data leakage and dimensionality issues.
**Defining Variables:**
* **$X$ (Independent Variables):** All remaining numerical and one-hot encoded columns.
* **$y$ (Dependent Variable):** The numerical `Risk_Label` column.

## 10. Pre-Processing Dataset Screenshot
*(Note for Student: Insert the screenshot of your final `processed_safecircle_rajpura_5002.csv` or `X_train_rajpura.csv` file here showing the numerical, cleaned data grid).*

## 11. Conclusion
In Continuous Evaluation-1, the foundational data pipeline for the SafeCircle project was successfully established. Disparate safety and weather datasets were successfully integrated, cleaned of null values, and transformed via median/mode imputation. The data was scaled using Min-Max and Standard Scalers, and categories were appropriately encoded. The successful generation of the `X_train` and `y_train` datasets confirms that the data is structured and optimized for algorithmic modeling.

## 12. Project Planning & Future Scope
**Next Steps for Model Development:**
1. **Model Selection:** Train and evaluate classification algorithms (e.g., Random Forest, XGBoost) on the prepared `X_train` and `y_train` splits.
2. **Hyperparameter Tuning:** Optimize the chosen model for high accuracy and minimal false negatives.
3. **Deployment:** Export the trained model and integrate it as a backend microservice.
4. **App Integration:** Connect the Flutter frontend to the Python backend to enable real-time risk predictions based on live device coordinates.
