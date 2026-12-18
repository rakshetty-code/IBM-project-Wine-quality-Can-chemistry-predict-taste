# 🍷 Wine Quality: Can Chemistry Predict Taste?

![Python](https://img.shields.io/badge/Python-3.x-blue?logo=python)
![IBM Project](https://img.shields.io/badge/IBM-Project-blue?logo=ibm)
![Data
Analysis](https://img.shields.io/badge/Data%20Analysis-Project-orange)
![Status](https://img.shields.io/badge/Status-Completed-success)

## 📌 Project Overview

**Wine Quality: Can Chemistry Predict Taste?** is a data analysis
project that explores the relationship between the chemical properties
of wine and its quality ratings.

The project analyzes both red and white wine datasets to understand how
different physicochemical properties are associated with wine quality.

Using Python, data cleaning, statistical analysis, correlation analysis,
and data visualization, this project provides insights into the chemical
factors associated with wine quality.

## 🎯 Project Objectives

-   Analyze the chemical composition of red and white wines.
-   Clean and preprocess the wine quality datasets.
-   Identify missing values and duplicate records.
-   Perform statistical analysis on wine characteristics.
-   Study correlations between chemical properties and wine quality.
-   Compare red wine and white wine characteristics.
-   Create visualizations and an HTML dashboard to present findings.

## 📊 Dataset Description

This project uses two datasets:

-   **`winequality-red.csv`** -- Red wine quality dataset.
-   **`winequality-white.csv`** -- White wine quality dataset.

### Dataset Attributes

  Attribute              Description
  ---------------------- -----------------------------
  Fixed Acidity          Amount of fixed acids
  Volatile Acidity       Amount of volatile acids
  Citric Acid            Citric acid content
  Residual Sugar         Remaining sugar content
  Chlorides              Salt content
  Free Sulfur Dioxide    Free sulfur dioxide level
  Total Sulfur Dioxide   Total sulfur dioxide level
  Density                Density of wine
  pH                     Acidity or alkalinity level
  Sulphates              Sulphate content
  Alcohol                Alcohol percentage
  Quality                Wine quality score

## 🛠️ Technologies Used

-   Python
-   Pandas
-   NumPy
-   Matplotlib
-   Seaborn
-   HTML
-   CSS
-   JavaScript
-   JSON
-   CSV

## ⚙️ Project Workflow

### 1. Data Collection

Collected red wine and white wine quality datasets.

### 2. Data Cleaning

-   Checked for missing values.
-   Identified and handled duplicate records.
-   Reviewed column names and data types.
-   Prepared the data for analysis.

### 3. Data Analysis

-   Calculated descriptive statistics.
-   Analyzed wine quality distributions.
-   Examined correlations between chemical properties and wine quality.
-   Compared characteristics of red and white wine.

### 4. Data Visualization

Explored the data using visualizations such as: - Wine quality
distribution. - Alcohol content versus quality. - Volatile acidity
versus quality. - Sulphates versus quality. - Correlation analysis. -
Alcohol distribution.

### 5. Dashboard Development

Created an HTML dashboard to present statistical information,
comparisons, and visual insights from the wine datasets.

## 📁 Project Structure

``` text
IBM-project-Wine-quality-Can-chemistry-predict-taste/
│
├── winequality-red.csv
├── winequality-white.csv
├── winequality.names
│
├── clean.py
├── analyze.py
│
├── cleaned_wine.csv
├── cleaning_report.html
├── dashboard.html
│
├── analysis_data.json
├── comparison.json
├── corr.json
├── distributions.json
├── distributions_compact.json
├── extra_data.json
├── rows_data.json
│
├── compute_all.ps1
├── compute_corr.ps1
├── compute_distributions.ps1
├── compute_extra.ps1
├── run_clean.ps1
│
└── README.md
```

*Note: The structure above is based on the project files identified
during repository review. Adjust it if your repository changes.*

## 🚀 How to Run the Project

### Prerequisites

-   Python 3.x
-   A web browser
-   Git (optional)

### Step 1: Clone the Repository

``` bash
git clone https://github.com/rakshetty-code/IBM-project-Wine-quality-Can-chemistry-predict-taste.git
```

### Step 2: Navigate to the Project Folder

``` bash
cd IBM-project-Wine-quality-Can-chemistry-predict-taste
```

### Step 3: Install Required Libraries

``` bash
pip install pandas numpy matplotlib seaborn
```

### Step 4: Run Data Cleaning

``` bash
python clean.py
```

### Step 5: Run Data Analysis

``` bash
python analyze.py
```

### Step 6: View the Dashboard

Open `dashboard.html` in your web browser to explore the wine quality
analysis dashboard.

## 📈 Areas of Analysis

-   **Quality Distribution:** Understand the distribution of wine
    quality scores.
-   **Correlation Analysis:** Explore relationships between chemical
    properties and wine quality.
-   **Alcohol Analysis:** Study alcohol content across different quality
    ratings.
-   **Acidity Analysis:** Examine the relationship between volatile
    acidity and wine quality.
-   **Red vs White Wine Comparison:** Compare chemical properties and
    quality distributions.

## 💡 Key Learnings

-   Working with real-world datasets.
-   Data cleaning and preprocessing.
-   Statistical analysis using Python.
-   Correlation and distribution analysis.
-   Comparing multiple datasets.
-   Data visualization techniques.
-   Presenting analysis through an HTML dashboard.

## 🏁 Conclusion

This project demonstrates how chemical properties can provide useful
insights into wine quality.

By analyzing red and white wine datasets, the project explores
relationships between chemical characteristics and quality ratings. The
analysis illustrates how data analytics can help identify patterns in
product quality.

## 👩‍💻 Author

**Rakshitha Shetty**

GitHub: [rakshetty-code](https://github.com/rakshetty-code)

**Project:** IBM -- Wine Quality: Can Chemistry Predict Taste?

------------------------------------------------------------------------

⭐ If you find this project interesting, please consider giving the
repository a star!
