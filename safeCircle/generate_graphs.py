import pandas as pd
import matplotlib.pyplot as plt
import seaborn as sns
import os

# Create folder to save graphs
if not os.path.exists('graphs'):
    os.makedirs('graphs')

print("Loading Transit Journey dataset...")
df = pd.read_csv('processed_safecircle_journey_5002.csv')

plt.style.use('ggplot')
sns.set_palette("Set2")

# ---------------------------------------------------------
# Graph 1: Journey Safety Status Distribution (Pie Chart)
# ---------------------------------------------------------
print("Generating Graph 1: Journey Safety Distribution...")
plt.figure(figsize=(8, 6))
status_counts = df['Journey_Safety_Status'].value_counts().sort_index()
labels = ['Safe / On-Track', 'Caution / Delay', 'Critical Threat Alert']
colors = ['#4CAF50', '#FFC107', '#F44336']
plt.pie(status_counts, labels=labels, autopct='%1.1f%%', startangle=140, colors=colors, explode=(0.02, 0.02, 0.08))
plt.title('Distribution of Journey Transit Safety Status (N=5000)', fontsize=14, fontweight='bold')
plt.savefig('graphs/1_Journey_Safety_Distribution.png', bbox_inches='tight')
plt.close()

# ---------------------------------------------------------
# Graph 2: Route Deviation Ratio vs Safety Status (Box Plot)
# ---------------------------------------------------------
print("Generating Graph 2: Route Deviation vs Safety Status...")
plt.figure(figsize=(8, 6))
sns.boxplot(x='Journey_Safety_Status', y='Route_Deviation_Ratio', data=df, palette=['#4CAF50', '#FFC107', '#F44336'])
plt.xticks([0, 1, 2], ['Safe', 'Caution', 'Threat Alert'])
plt.title('Route Detour / Deviation Ratio vs Safety Alert', fontsize=14, fontweight='bold')
plt.xlabel('Safety Status')
plt.ylabel('Route Deviation Ratio ((Actual - Planned) / Planned)')
plt.savefig('graphs/2_Route_Deviation_vs_Safety.png', bbox_inches='tight')
plt.close()

# ---------------------------------------------------------
# Graph 3: Correlation Heatmap (Telemetry & Engineered Features)
# ---------------------------------------------------------
print("Generating Graph 3: Correlation Heatmap...")
plt.figure(figsize=(9, 7))
numeric_cols = [
    'Planned_Distance_KM', 'Actual_Distance_KM', 'Average_Speed_KMPH', 
    'Idle_Stop_Minutes', 'Total_Duration_Minutes', 'Route_Deviation_Ratio', 
    'Suspicious_Stop_Score', 'Journey_Safety_Status'
]
corr = df[numeric_cols].corr()
sns.heatmap(corr, annot=True, cmap='coolwarm', fmt=".2f", linewidths=0.5)
plt.title('Transit Telemetry Feature Correlation Heatmap', fontsize=14, fontweight='bold')
plt.savefig('graphs/3_Correlation_Heatmap.png', bbox_inches='tight')
plt.close()

# ---------------------------------------------------------
# Graph 4: Night Vulnerability Impact on Threat Alerts (Bar Plot)
# ---------------------------------------------------------
print("Generating Graph 4: Nighttime Impact on Threat Alerts...")
plt.figure(figsize=(8, 6))
sns.countplot(x='Is_Night', hue='Journey_Safety_Status', data=df, palette=['#4CAF50', '#FFC107', '#F44336'])
plt.title('Day vs Night Distribution of Journey Safety Status', fontsize=14, fontweight='bold')
plt.xticks([0, 1], ['Daytime Travel', 'Nighttime / Evening Travel'])
plt.xlabel('Time Context')
plt.ylabel('Number of Journeys')
plt.legend(['Safe', 'Caution', 'Threat Alert'], title='Safety Status')
plt.savefig('graphs/4_Night_Vulnerability_Impact.png', bbox_inches='tight')
plt.close()

# ---------------------------------------------------------
# Graph 5: Idle Stoppage vs Route Deviation (Scatter Plot)
# ---------------------------------------------------------
print("Generating Graph 5: Idle Stop vs Route Deviation (Scatter)...")
plt.figure(figsize=(9, 7))
sns.scatterplot(
    x='Route_Deviation_Ratio', 
    y='Idle_Stop_Minutes', 
    hue='Journey_Safety_Status', 
    palette=['#4CAF50', '#FFC107', '#F44336'],
    data=df, 
    alpha=0.75
)
plt.title('Scatter Plot: Idle Stoppage vs Route Deviation Detour', fontsize=14, fontweight='bold')
plt.xlabel('Route Deviation Ratio')
plt.ylabel('Idle Stop Minutes (Standardized)')
plt.legend(['Safe', 'Caution', 'Threat Alert'], title='Safety Status')
plt.savefig('graphs/5_Idle_vs_Deviation_Scatter.png', bbox_inches='tight')
plt.close()

# ---------------------------------------------------------
# Graph 6: Route Deviation Distribution (Histogram)
# ---------------------------------------------------------
print("Generating Graph 6: Route Deviation Distribution (Histogram)...")
plt.figure(figsize=(8, 6))
sns.histplot(df['Route_Deviation_Ratio'], bins=30, kde=True, color='purple')
plt.title('Histogram of Transit Route Deviation Ratio', fontsize=14, fontweight='bold')
plt.xlabel('Route Deviation Ratio')
plt.ylabel('Frequency')
plt.savefig('graphs/6_Histogram_Route_Deviation.png', bbox_inches='tight')
plt.close()

print("\nSuccess! All 6 transit safety graphs saved in 'graphs/' folder.")
print("You can drag and drop these PNG files directly into your PPT presentation.")
