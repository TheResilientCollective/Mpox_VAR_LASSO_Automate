# Cumulative surveillance proxy experiment — results and release decision

Successful run [49693079764](https://github.com/TheResilientCollective/Mpox_VAR_LASSO_Automate/actions/runs/49693079764), job 153071465144, results artifact 16952730890. Inputs artifact 16951431773 derived from locked run 49593779451. All workflow steps passed. Same 100-week source vintage, 26 paired targets, ten series (nine external predictors plus San Diego), lambda 0.1, lag 25, two-week horizon; no Philadelphia, no retuning. San Diego and LA unchanged. Exact raw-reported baseline reproduced.

|Method|MAE|RMSE|Bias|Slope-weighted MAE|Slope-weighted RMSE|
|---|---:|---:|---:|---:|---:|
|VAR reported weekly|2.6023|4.6125|-0.7418|9.8076|12.1814|
|VAR positive increments|2.1935|4.3736|-1.2113|9.9208|12.5159|
|VAR revision debt|2.2731|4.3665|-1.1657|9.9031|12.3440|
|AR-LASSO|2.7971|5.8101|-0.3735|9.2794|11.3464|
|ARIMA|2.5433|5.2270|-0.7991|9.8624|12.1346|
|Persistence|2.2692|4.3012|-0.6538|9.6333|11.9875|
|NB AR-LASSO|3.3370|7.4693|-0.1460|10.3846|12.6838|

Positive increments lower ordinary MAE 15.7%, revision debt 12.7% versus raw reported VAR. Ordinary RMSE falls 5.2% and 5.3%, respectively. However slope-weighted RMSE increases 2.7% and 1.3%; both increase negative bias. Persistence remains best ordinary RMSE and AR-LASSO best weighted RMSE. November 1 observed 20; raw VAR 2.598, positive 2.139, revision debt 2.423, AR-LASSO 3.988. No outbreak advantage recovered. Do not remove this week from primary evaluation. Latest common origin Nov 22 and target Dec 6: raw 10.953, positive 11.665, debt 11.351; all retrospective/stale as of Dec 15. Not current forecasts.

Decision: no promotion of either cumulative variant; preserve archived signals and research model. These are retrospective point estimates on a small sample, not statistical proof of relative superiority or prospective validation. More surveillance volume does not establish correctly timed incidence. A prospective study needs timestamped release vintages and an explicit incidence/availability definition; reporting lag must be handled separately. No production changes authorized by these results.
