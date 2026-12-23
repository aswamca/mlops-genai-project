# Predictive ML to GenAI Business Report Guide

## Purpose

This guide defines the first LLM stage for the PredML application after predictive forecast generation.

The current implementation already does three things:

1. The forecasting API calculates the forecast and writes an aggregated CSV to S3.
2. The UI displays the forecast JSON to the user.
3. ReportLab creates a PDF containing verified metrics, a trend chart, and highest forecast periods.
4. When Bedrock reporting is enabled, the API requests a grounded narrative and includes it in the PDF.

The PDF metrics and chart remain deterministic. Bedrock supplies only validated business narrative. The report response and UI distinguish a validated Bedrock response from a disabled call or deterministic fallback.

## What the LLM Will and Will Not Do

### LLM responsibilities

The LLM should transform verified forecast metrics into concise business language:

- Executive summary
- Likely cost trend
- Periods requiring management attention
- Budget or capacity implications
- Suggested operational actions
- Short assumptions and caveats

### LLM must not do

The LLM must not calculate forecast values, invent revenue or cost data, or replace the predictive model.

All numbers must come from:

- The forecast CSV in S3
- The existing XGBoost champion model
- Deterministically calculated totals, averages, minimums, maximums, and trend percentages

The PDF can render only values that have passed a schema and numeric validation step.

## Recommended Architecture

The LLM does not create the PDF. It returns business narrative text as structured JSON. Python and ReportLab create the final PDF.

```text
UI
  |
  | Run forecast
  v
FastAPI /forecast
  |
  | XGBoost champion model
  v
Forecast DataFrame
  |
  +--> Timestamped CSV in S3: output/predictions/batch/forecast/
  |
  | Generate business report
  v
FastAPI /reports/forecast
  |
  +--> Load forecast CSV
  +--> Calculate verified metrics: total, average, minimum, maximum, trend
  +--> Build a redacted business-context JSON
  +--> Send that context to Amazon Bedrock
  |
  v
Amazon Bedrock
  |
  +--> Return business narrative as JSON
  +--> Executive summary
  +--> Trend assessment
  +--> Management attention points
  +--> Recommended actions
  +--> Assumptions and caveats
  |
  v
FastAPI /reports/forecast
  |
  +--> Validate the JSON fields and text
  +--> Reject unsupported numeric claims
  +--> Use deterministic fallback text if validation or Bedrock fails
  +--> Pass verified metrics and validated narrative to Python
  |
  v
Python + ReportLab
  |
  +--> Apply the fixed report layout
  +--> Draw title, summary, key figures, chart, and tables
  +--> Insert the LLM narrative JSON text
  +--> Generate the PDF deterministically
  |
  v
PDF in S3: reports/forecast/
  |
  v
Browser download
```

### Deterministic report tasks

Python, not the LLM, performs these tasks:

- Reading the forecast CSV
- Calculating totals, averages, minimums, maximums, and trend percentages
- Selecting the highest forecast periods
- Drawing the PDF layout and chart
- Adding the model version, generated date, and source S3 URI
- Formatting all numbers and currency values
- Saving the PDF to S3

### LLM report tasks

The LLM only produces short business-language fields in the structured JSON response:

- Executive summary
- Trend assessment
- Management attention points
- Recommended actions
- Assumptions and caveats

The LLM does not receive or create the final PDF, and it does not calculate the forecast values. If Bedrock is unavailable or returns invalid JSON, Python uses the existing deterministic business-summary text and still generates the PDF.

## Recommended LLM

Use Amazon Bedrock as the first AWS-hosted implementation.

Default model for the first implementation:

```text
amazon.nova-lite-v1:0
```

Reason:

- AWS-hosted and accessible from the existing EKS IRSA architecture.
- Suitable for concise structured business text.
- Lower cost and latency than larger reasoning models.
- No Ollama pod or model management is required in EKS.

Recommended fallback model:

```text
amazon.nova-micro-v1:0
```

Amazon may change Bedrock model availability by region and account. The model ID should therefore be stored in a Kubernetes environment variable rather than hardcoded:

```text
BEDROCK_REPORT_MODEL_ID=amazon.nova-lite-v1:0
BEDROCK_REGION=ap-southeast-2
BEDROCK_ENABLED=true
```

Later upgrades can use a stronger Bedrock model, but report structure and validation should remain unchanged.

The existing local Ollama `llama3.2:1b` and `llama3.2:3b` setup is useful for local development and prompt experiments, but it is not the recommended AWS production runtime. Requiring Ollama inside EKS would add a model server, GPU sizing, scaling, and security complexity.

## Jenkins Deployment Flow

Jenkins is the deployment control plane for this feature.

```text
GitHub push
  -> Jenkins deploy
  -> Terraform updates IRSA permissions
  -> Jenkins builds/pushes the API image
  -> Jenkins updates the API deployment
  -> Jenkins rolls out the AWS Load Balancer Controller and Ingress
  -> UI calls the deployed FastAPI report endpoint
```

Jenkins should supply only configuration. It should not send forecast data to a public LLM endpoint and should not embed secrets in the repository.

Required Jenkins/IRSA configuration:

- Enable Bedrock `InvokeModel` for the API role.
- Restrict the permission to the selected model ARN or add the AWS-managed account/region model resource pattern allowed by the Bedrock service.
- Set `BEDROCK_REPORT_MODEL_ID` in the Kubernetes deployment.
- Set `BEDROCK_REGION` to `ap-southeast-2` or the deployed Bedrock region.
- Preserve S3 read/write permissions for forecast CSV and report PDF prefixes.

Example Kubernetes environment variables:

```yaml
- name: BEDROCK_REPORT_MODEL_ID
  value: "amazon.nova-lite-v1:0"
- name: BEDROCK_REGION
  value: "ap-southeast-2"
- name: BEDROCK_ENABLED
  value: "true"
```

## IRSA Permission Example

The API pod should receive permission to invoke Bedrock and read/write only its report prefixes.

```hcl
{
  Effect = "Allow"
  Action = ["bedrock:InvokeModel"]
  Resource = "arn:aws:bedrock:ap-southeast-2::foundation-model/amazon.nova-lite-v1:0"
}
```

S3 permissions for the existing API role should include:

```text
GetObject: output/predictions/batch/forecast/*
PutObject: reports/forecast/*
ListBucket: predictions/batch/forecast/* and reports/forecast/*
```

The selected model ARN must be verified against Bedrock model access in the target AWS account and region.

## API Flow

The current forecast endpoint is:

```text
POST /forecast
```

It returns:

- Frequency
- Row count
- S3 source CSV URI
- Forecast rows

The report endpoint is:

```text
POST /reports/forecast
```

The endpoint should accept either:

- `source_uri`: the saved forecast CSV in S3
- `forecasts`: rows from the most recent forecast response

The implementation stages should be:

1. Load forecast rows from S3 when `source_uri` is present.
2. Validate the required `label` and `predicted_cost` fields.
3. Convert values to numeric values and reject missing or invalid rows.
4. Calculate the same deterministic metrics used in the PDF.
5. If Bedrock is enabled, pass verified metrics to the model.
6. Parse and validate the LLM JSON response.
7. If the response is invalid or Bedrock fails, use the deterministic business summary.
8. Generate the PDF with ReportLab.
9. Upload the PDF to S3.
10. Return the PDF to the browser and expose the report S3 key in a response header.

## Prompt Contract

The LLM receives verified metrics, not raw forecast JSON or customer data.

Example context:

```json
{
  "frequency": "daily",
  "period_count": 23,
  "forecast_total": 184500.25,
  "average_period": 8021.75,
  "minimum_period": 6200.10,
  "maximum_period": 10850.40,
  "trend_percent": 7.4,
  "highest_periods": [
    {"label": "2026-12-21", "predicted_cost": 10850.40},
    {"label": "2026-12-20", "predicted_cost": 10520.30}
  ]
}
```

Example system instruction:

```text
You are a business reporting assistant for a cost forecasting application.
Use only the metrics in the supplied context.
Do not calculate, infer, or invent additional numbers.
Clearly distinguish forecast estimates from recommendations.
Return valid JSON only.
```

Expected structured response:

```json
{
  "executive_summary": "string",
  "trend_assessment": "string",
  "management_attention": ["string"],
  "recommended_actions": ["string"],
  "assumptions_and_caveats": ["string"]
}
```

## LLM Safety and Reliability

1. Never send product master details or other sensitive fields unless required and approved.
2. Send aggregates and the highest-period list, not every source transaction.
3. Add a maximum input token limit and output token limit.
4. Reject output that is not valid JSON.
5. Validate every expected key and field type.
6. Reject output containing unsupported numeric claims.
7. Treat all LLM text as draft analysis, not a financial guarantee.
8. Keep deterministic report text available as a fallback.
9. Add CloudWatch logs for model, latency, token usage, fallback reason, and report S3 key.
10. Do not log raw prompts containing confidential values.

## Bedrock Integration Pseudocode

```python
import boto3

bedrock = boto3.client("bedrock-runtime", region_name=aws_region)

response = bedrock.invoke_model(
    modelId=model_id,
    contentType="application/json",
    accept="application/json",
    body=json.dumps({
        "messages": [{
            "role": "user",
            "content": [{
                "text": prompt
            }]
        }],
        "inferenceConfig": {
            "maxTokens": 700,
            "temperature": 0.2,
            "topP": 0.9
        }
    }),
)

body = json.loads(response["body"].read())
```

The response format differs between Bedrock model families. The implementation should adapt only the parser, while preserving the validated JSON contract in the application.

## PDF Report Output

The first PDF report should contain:

- PredML title and model version
- Forecast frequency and generated date
- Executive summary
- Forecast total and average period
- Minimum and maximum periods
- Trend line chart
- Highest forecast periods
- LLM-generated management actions when Bedrock is enabled
- Assumptions and caveats
- Source forecast S3 URI

The first implementation may use the current ReportLab layout. Later revisions can improve branding and add tables or a company logo.

## S3 Layout

```text
s3://predml-data-ap-southeast-2/
  output/predictions/batch/forecast/
    forecast_daily_20261223_125948.csv
  reports/forecast/
    forecast_daily_20261223_130401.pdf
```

Each forecast remains reproducible from its timestamped CSV.

## CI/CD Changes

The Jenkins EKS pipeline should add:

1. Dependency installation for `reportlab` and Bedrock SDK support.
2. Terraform IAM validation for Bedrock `InvokeModel`.
3. Kubernetes manifest environment variables for model and region.
4. API image build and rollout.
5. Health checks for `/health`.
6. A smoke test calling `/reports/forecast` with a small test forecast.
7. A PDF header and S3 object verification.

Optional Jenkins parameters:

```text
BEDROCK_REPORT_MODEL_ID
BEDROCK_ENABLED
BEDROCK_REGION
LLM_MAX_OUTPUT_TOKENS
LLM_TEMPERATURE
```

## Rollout Plan

### Phase 1: Deterministic report

Status: Implemented.

- Generate PDF from forecast rows.
- Save PDF to S3.
- Download PDF from the UI.
- Add deterministic business summary.

### Phase 2: Bedrock narrative

Status: Implemented in the AWS API. The EKS deployment enables Amazon Nova Lite by default; local or other deployments must set `BEDROCK_ENABLED=true`.

- Invoke Bedrock using verified aggregate metrics.
- Validate the structured JSON response and reject numeric claims.
- Include validated narrative on a separate PDF page.
- Show `X-LLM-Status` in the report response and UI; only a validated response is marked `success`.
- Fall back to the deterministic report when Bedrock is disabled, unavailable, or returns invalid output.
- Log status, model, latency, token usage, and a failure reason without logging forecast data or prompts.

### Verify a Live Bedrock Report Call

The forecast request does not call Bedrock. The LLM request happens when you click **Generate PDF report**.

1. Confirm the deployed API has the Bedrock settings:

   ```powershell
   kubectl describe deployment predml-api -n predml |
     Select-String -Pattern "BEDROCK_"
   ```

   The deployment should have `BEDROCK_ENABLED=true`, `BEDROCK_REPORT_MODEL_ID=amazon.nova-lite-v1:0`, and `BEDROCK_REGION` set to the intended AWS region. Also confirm the API IRSA role has `bedrock:InvokeModel` for the model and model access is enabled for the AWS account and region.

2. Run a forecast in the UI, then click **Generate PDF report**. A successful call is confirmed in the UI by:

   ```text
   Bedrock call succeeded; narrative validated (amazon.nova-lite-v1:0).
   ```

   The generated PDF should include an **AI-Generated Business Insights** page. The API marks the call successful only after it has parsed and validated the Bedrock response.

3. Check the API pod logs soon after generating the report:

   ```powershell
   kubectl logs -n predml deployment/predml-api --since=15m |
     Select-String "forecast_report_bedrock"
   ```

   A successful entry looks like:

   ```text
   forecast_report_bedrock status=success model=amazon.nova-lite-v1:0 region=ap-southeast-2 duration_ms=... input_tokens=... output_tokens=... reason=validated_response
   ```

   Token counts may be `None` if Bedrock does not include usage metadata; `status=success` means the invocation returned a valid narrative.

4. If the UI or logs show a fallback:

   - `status=disabled`: check that `BEDROCK_ENABLED=true` is set on the deployed API, then redeploy it.
   - `reason=AccessDeniedException`: check the API IRSA role policy and apply the EKS Terraform IAM change.
   - `reason=bedrock_request_failed`: check the API's AWS credentials/IRSA, region, and connectivity to Bedrock.
   - `reason=invalid_response`: Bedrock responded, but the result did not match the required narrative schema or included unverified numeric claims.
   - No `forecast_report_bedrock` entry: verify the report request reached the updated API deployment and expand `--since=15m` if needed.

   The API logs status, model, elapsed time, token counts, and a failure reason; they do not log the prompt or forecast data.

### Phase 3: Scheduled reports

- Jenkins or EventBridge starts a forecast/report job.
- Report uses a saved S3 forecast or creates a new forecast.
- PDF is uploaded to S3.
- Optional notification is sent to business users.

### Phase 4: Advanced GenAI

- Compare forecast periods.
- Explain drift or model changes.
- Retrieve policy documents through RAG.
- Answer user questions using approved report context.
- Add human approval for recommendations.

## Recommended First Model Choice

For this project, the first production choice should be:

```text
Amazon Nova Lite 1.0
Model ID: amazon.nova-lite-v1:0
Region: ap-southeast-2
Temperature: 0.2
Maximum output: approximately 700 tokens
```

Nova Lite is appropriate because the first task is a constrained summary of structured forecast metrics, not deep reasoning or code generation.

## Definition of Done

The LLM-enhanced reporting feature is complete when:

- A forecast CSV exists in S3.
- Verified metrics are extracted deterministically.
- Bedrock returns a validated structured narrative or a fallback summary is used.
- A PDF is generated with chart and narrative sections.
- The PDF is downloadable in the UI.
- The PDF is saved to `reports/forecast/` in S3.
- Jenkins deploys the Bedrock configuration and IAM permissions.
- CloudWatch logs show success or fallback behavior without sensitive prompt content.
