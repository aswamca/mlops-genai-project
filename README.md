# PredML

PredML is a predictive machine-learning operations project for preparing data,
training and registering models, serving predictions, and monitoring model
behavior. It supports local development with Python and Docker and provides AWS
deployment infrastructure through SageMaker, S3, ECR, MLflow, Feature Store,
EventBridge, Terraform, and Jenkins.

## What this project does

The main PredML workflow is:

```text
Raw data
  -> preprocessing
  -> feature engineering and Feature Store
  -> model training
  -> model registration
  -> batch or real-time inference
  -> monitoring, forecasting, and rollback
```

The batch container uses the `STAGE` environment variable to run the required
pipeline stage:

- `01_preprocess`
- `02_feature_engineering`
- `03_feature_store`
- `04_train_model`
- `05_register_model`
- `06_batch_inference`
- `08_model_monitoring`
- `09_forecast`
- `10_rollback`

The real-time API is implemented separately in `src/07_realtime_inference.py`.

## Reporting and GenAI documentation

- [Predictive ML to GenAI Business Report Implementation](docs/PREDICTIVE_ML_LLM_REPORT_IMPLEMENTATION.md)

## Repository structure

```text
PredML/
|-- src/                         Python pipeline and inference code
|-- docker/                      Dockerfiles and container dependencies
|-- k8s/                         Kubernetes deployments and jobs
|-- AWS/                         AWS setup documentation and Terraform
|   `-- terraform/
|       |-- main.tf              Root Terraform module
|       |-- backend.tf            S3 remote-state configuration
|       |-- variables.tf         Terraform inputs
|       |-- outputs.tf            Terraform outputs
|       `-- modules/              Reusable AWS modules
|           |-- s3/
|           |-- ecr/
|           |-- iam/
|           |-- sagemaker/
|           `-- eventbridge/
|-- data/                        Local data files and generated datasets
|-- model/                       Local model artifacts
|-- predictions/                 Local prediction output
|-- monitoring/                  Local monitoring output
`-- mlruns/                      Local MLflow tracking data

cicd/
|-- Jenkinsfile-batch            Build/push batch image and trigger training
|-- Jenkinsfile-sagemaker-trigger
|                                 Wait for training promotion, then trigger inference
`-- Jenkinsfile.terraform        Validate, plan, apply, or destroy Terraform
```

## Prerequisites

- Python 3.12 recommended for the local environment
- Docker, when running containers
- AWS CLI, when using AWS resources
- Terraform, when deploying infrastructure
- Jenkins, when using the CI/CD pipelines

AWS deployment requires permissions for the services used by the Terraform
modules. Configure AWS credentials through your local AWS profile or Jenkins
credentials; never store access keys in this repository.

## Local setup - run in order

Use the existing Python 3.12 environment because it is compatible with the pinned MLflow and data-science packages.

### 1. Activate the existing `.venvpython312` environment

From the repository root:

```powershell
cd E:\Projects\mlops-genai-project
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
. .\.venvpython312\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
python -c "import sys, mlflow; print(sys.version); print('MLflow', mlflow.__version__)"
```

The expected Python version is `3.12.x` and the expected MLflow version is `3.18.0`. Do not create or use `.venv` for this run unless you also install Python 3.12 dependencies there.

### 2. Start MLflow

Open one terminal, activate the environment, and keep this terminal running:

```powershell
cd E:\Projects\mlops-genai-project
. .\.venvpython312\Scripts\Activate.ps1
python -m mlflow server `
  --backend-store-uri "sqlite:///E:/Projects/mlops-genai-project/PredML/mlruns/mlruns.db" `
  --default-artifact-root "mlflow-artifacts:/" `
  --artifacts-destination "file:///E:/Projects/mlops-genai-project/PredML/mlruns/artifacts" `
  --serve-artifacts `
  --host 127.0.0.1 `
  --port 5000
```

Do not use `mlflow.exe` if Windows Application Control blocks the launcher. Use `python -m mlflow` instead.

Open the MLflow UI:

```text
http://127.0.0.1:5000
```

### 3. Run the complete training pipeline

Open a second terminal:

```powershell
cd E:\Projects\mlops-genai-project
. .\.venvpython312\Scripts\Activate.ps1
$env:MLFLOW_TRACKING_URI = "http://127.0.0.1:5000"
cd .\PredML\src

python 00_generate_raw_data.py
python 01_preprocess.py
python 02_feature_engineering.py
python 03_feature_store.py
python 04_train_model.py
python 05_register_model.py
```

Stage explanations:

1. `00_generate_raw_data.py` creates the demo source data and intentionally injects missing values for testing.
2. `01_preprocess.py` cleans missing and outlier values.
3. `02_feature_engineering.py` creates sales, cost, time and lag features.
4. `03_feature_store.py` writes offline and online feature files.
5. `04_train_model.py` trains and registers an XGBoost challenger.
6. `05_register_model.py` compares test MAPE and promotes or rejects the challenger.

Lower test MAPE is better. A challenger is promoted only when it is lower than the current champion. A missing champion makes the first registered model the champion.

### 4. Run batch inference

From the same pipeline terminal:

```powershell
python 06_batch_inference.py
```

Check the generated CSV under:

```text
PredML/predictions/batch/
```

### 5. Start the realtime API

Keep MLflow running, open a third terminal, and run:

```powershell
cd E:\Projects\mlops-genai-project
. .\.venvpython312\Scripts\Activate.ps1
$env:MLFLOW_TRACKING_URI = "http://127.0.0.1:5000"
cd .\PredML
python .\src\07_realtime_inference.py
```

Open Swagger UI:

```text
http://localhost:8000/docs
```

Use `GET /health` and `POST /predict` for a basic UI test:

```json
{
  "product_id": "PRD001",
  "region": "NA",
  "sales": 190000
}
```

Other useful URLs:

```text
http://localhost:8000/
http://localhost:8000/health
http://localhost:8000/redoc
http://localhost:8000/openapi.json
```

### 6. Optional monitoring and rollback

```powershell
python 08_model_monitoring.py baseline
python 08_model_monitoring.py monitor
python 10_rollback.py --list
python 10_rollback.py --to-version 4
```

Replace `4` with an existing registered MLflow version for rollback testing.

## Docker setup - run in order

The Docker Compose configuration is at [`PredML/docker/docker-compose.yml`](./PredML/docker/docker-compose.yml). Docker provides an isolated local MLflow server, API container and batch-job container.

Run all commands from the `PredML` directory.

### 1. Generate raw data locally

Docker intentionally does not generate the raw CSV. Create it with the Python environment:

```powershell
cd E:\Projects\mlops-genai-project
. .\.venvpython312\Scripts\Activate.ps1
cd .\PredML
python .\src\00_generate_raw_data.py
```

Confirm the source file exists:

```text
PredML/data/01_raw/raw_data_pharma_transactions.csv
```

### 2. Build and start MLflow and the API

```powershell
cd E:\Projects\mlops-genai-project\PredML
docker compose -f .\docker\docker-compose.yml build
docker compose -f .\docker\docker-compose.yml up -d mlflow api
docker compose -f .\docker\docker-compose.yml ps
```

Open:

```text
MLflow: http://localhost:5000
API: http://localhost:8000
Swagger: http://localhost:8000/docs
```

### 3. Run training stages in sequence

Run each stage with the `STAGE` environment variable:

```powershell
docker compose -f .\docker\docker-compose.yml run --rm -e STAGE=01_preprocess batch
docker compose -f .\docker\docker-compose.yml run --rm -e STAGE=02_feature_engineering batch
docker compose -f .\docker\docker-compose.yml run --rm -e STAGE=03_feature_store batch
docker compose -f .\docker\docker-compose.yml run --rm -e STAGE=04_train_model batch
docker compose -f .\docker\docker-compose.yml run --rm -e STAGE=05_register_model batch
```

Do not skip preprocessing or feature-store stages. Training reads the offline feature parquet created by stage 3.

### 4. Run batch inference

```powershell
docker compose -f .\docker\docker-compose.yml run --rm -e STAGE=06_batch_inference batch
```

Results are written to:

```text
PredML/predictions/batch/
```

### 5. Test the Docker API

Open Swagger:

```text
http://localhost:8000/docs
```

Then test:

- `GET /health`
- `POST /predict` with `PRD001`, `NA`, and sales `190000`
- `POST /forecast` using valid start/end dates

PowerShell health check:

```powershell
Invoke-RestMethod -Method Get -Uri http://localhost:8000/health
```

PowerShell prediction check:

```powershell
$body = @{ product_id='PRD001'; region='NA'; sales=190000 } | ConvertTo-Json
Invoke-RestMethod -Method Post -Uri http://localhost:8000/predict -ContentType 'application/json' -Body $body
```

### 6. Stop Docker

Stop the API and MLflow containers:

```powershell
docker compose -f .\docker\docker-compose.yml stop api mlflow
```

Remove containers and the Compose network:

```powershell
docker compose -f .\docker\docker-compose.yml down
```

Data, MLflow metadata and predictions remain on the host because the Compose file mounts `data`, `mlruns`, `model`, `predictions` and `monitoring`.

## AWS infrastructure

The Terraform root module is
[`PredML/AWS/terraform`](./PredML/AWS/terraform). It provisions the supporting
PredML resources through reusable modules:

- S3 data and artifact bucket
- ECR repositories for batch and API images
- SageMaker and EventBridge IAM roles
- SageMaker MLflow tracking server
- SageMaker Feature Store feature group
- EventBridge schedules for batch inference and monitoring

Create local Terraform values without committing them:

```powershell
Set-Location .\PredML\AWS\terraform
Copy-Item .\terraform.tfvars.example .\terraform.tfvars
```

Review the values, then run:

```powershell
terraform init
terraform validate
terraform plan -var-file="terraform.tfvars"
terraform apply -var-file="terraform.tfvars"
```

The S3 state bucket configured in
[`backend.tf`](./PredML/AWS/terraform/backend.tf) must already exist before
normal `terraform init`. See [`PredML/AWS/Setup.txt`](./PredML/AWS/Setup.txt)
for the broader AWS setup and service workflow.

## Jenkins, SageMaker and AWS deployment - run in order

This section starts after AWS infrastructure has been created by Terraform.

### 1. Open Jenkins and complete the initial login

Jenkins is installed locally as a Windows service. Open it in a browser:

```text
http://localhost:8081
```

If Jenkins is using a different port, open the Jenkins Windows service configuration or check the Jenkins URL shown in the setup wizard. This project’s confirmed local listener is port `8081`, not the default `8080`.

When Jenkins opens the setup wizard, read the initial administrator password:

```powershell
Get-Content "C:\ProgramData\Jenkins\.jenkins\secrets\initialAdminPassword"
```

Then:

1. Enter the initial administrator password.
2. Select **Install suggested plugins**.
3. Create a Jenkins administrator username and password.
4. Confirm the Jenkins URL as:

```text
http://localhost:8081/
```

A normal Jenkins user login is then:

```text
http://localhost:8081/login
```

### 2. Configure Jenkins credentials

Create these Jenkins credentials:

- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- `AWS_ACCOUNT_ID`

Use IAM roles or Jenkins credentials rather than committing AWS keys to Git.

### 3. Create Jenkins jobs

Create three Pipeline jobs:

1. `PredML-Terraform` using [`cicd/Jenkinsfile.terraform`](./cicd/Jenkinsfile.terraform).
2. `PredML-Images` using [`cicd/Jenkinsfile-batch`](./cicd/Jenkinsfile-batch).
3. `PredML-SageMaker-Trigger` using [`cicd/Jenkinsfile-sagemaker-trigger`](./cicd/Jenkinsfile-sagemaker-trigger).

### 4. Create AWS infrastructure

Run `PredML-Terraform` with `TF_ACTION=plan`, review the plan, then run it with `TF_ACTION=apply`.

Confirm that Terraform created:

- S3 bucket
- SageMaker MLflow server
- SageMaker Feature Store resources
- ECR batch and API repositories
- Required IAM roles

### 5. Register SageMaker pipelines

From the repository root:

```powershell
python .\cicd\register_sagemaker_pipelines.py
```

The pipeline registration script creates the training and inference pipelines used by Jenkins.
Each execution-graph step has a description of its specific work instead of a
generic “Process data” label.

### 6. Build and push images

Run `PredML-Images` in Jenkins. It builds and pushes:

- `predml-batch:<build-number>`
- `predml-batch:latest`
- `predml-api:batchapi-sha-<hash>` when the API build inputs change

Use **Build with Parameters** and select `BUILD_TARGET`:

- `auto` builds the image(s) affected by changed files (the default for push triggers).
- `batch` builds only the batch image.
- `api` builds only the realtime API image.
- `both` builds both images.

The batch image keeps its three newest numeric build tags and the mutable
`latest` tag. The batch API image is tagged from its Dockerfile and copied
build-input content; Jenkins checks ECR first and skips the API build and push
when the corresponding `batchapi-sha-<hash>` image already exists. The EKS
pipeline uses `eksapi-sha-<hash>` for its separate API image in the same
repository. Jenkins also removes the pushed local Docker tags.

When running the SageMaker trigger manually, enter only the immutable batch image tag, such as `16`, in `ECR_IMAGE_TAG`. Do not enter a full image URI or `ECR_IMAGE_TAG=16`.

### 7. Run SageMaker training and promotion gate

Run `PredML-SageMaker-Trigger` with:

```text
S3_BUCKET=<terraform bucket>
PROMOTION_MARKER_KEY=models/cost_forecaster/champion_promotion.json
ECR_IMAGE_TAG=<immutable build number>
TRAINING_PIPELINE=PredML-Training-Pipeline
BATCH_PIPELINE=PredML-Batch-Inference-Pipeline
REALTIME_PIPELINE=PredML-Realtime-Inference-Pipeline
```

The Jenkins job:

1. Verifies the batch image in ECR.
2. Records the previous promotion marker.
3. Starts the SageMaker training pipeline.
4. Waits for success or reports SageMaker step failures.
5. Checks whether the promotion marker changed.
6. Starts batch and realtime inference only after a champion promotion.

The first registered model is promoted automatically. Later challengers are promoted only when their test MAPE is lower than the current champion.

### 8. Verify SageMaker results

Check in AWS:

- SageMaker > Pipelines for training and inference execution status
- MLflow for registered versions and `champion`/`previous` aliases
- S3 `processed/`, `features/`, `output/predictions/batch/` and `models/cost_forecaster/` prefixes
- CloudWatch logs for pipeline and container failures

### 9. UI and API testing

After the realtime inference pipeline is deployed or the EKS API is restarted:

```text
https://<your-route53-name>/health
https://<your-route53-name>/docs
```

Use `POST /predict` with:

```json
{
  "product_id": "PRD001",
  "region": "NA",
  "sales": 190000
}
```

Confirm the response includes:

- `predicted_cost`
- `model_version`
- `confidence`
- `feature_as_of`
- `feature_source`

A rejected challenger does not change the champion marker and does not start batch or realtime inference.

### End-to-end execution flow

The complete flow after a training run is:

```text
Jenkins image validation
        |
        v
SageMaker training pipeline
  01_preprocess
        |
  02_feature_engineering
        |
  03_feature_store
        |
  04_train_model
        |
  05_register_model
        |
        v
MLflow champion/challenger decision
        |
        +-- challenger rejected --> retain current champion
        |                           SageMaker step mirrors it only if missing
        |
        +-- champion promoted
                v
  11_register_sagemaker_model
        |
        +--> SageMaker Model Registry
             PendingManualApproval
             (no endpoint created yet)
```

The stages in the training pipeline run sequentially. `01_preprocess` reads
the raw input from the S3 `input/` prefix, `02_feature_engineering` creates
the model features, and `03_feature_store` writes the offline and online
features. `04_train_model` trains a challenger and logs its model, metrics,
and metadata to the SageMaker MLflow Tracking Server.

Preprocessing treats `actual_cost` as a required training label. Rows where
`actual_cost` is missing are excluded from the training dataset and written to
`processed/ops_data_quality_review.csv` (or `data/02_processed/` locally) for
the Ops team to verify and backfill. The pipeline never imputes a missing
actual cost, because doing so would create a fabricated target. Missing
`sales` is median-imputed within `product_id` and `region`; if no such median
exists, that row is also sent to the Ops review file.

`05_register_model` compares the challenger `test_mape` with the current
champion. The first registered model is promoted automatically. On later
runs, the challenger is promoted only when it improves the champion. A
successful promotion assigns the MLflow `champion` alias and writes
`models/cost_forecaster/champion_promotion.json` to S3.

After stage 5, AWS-only stage `11_register_sagemaker_model` mirrors the
current MLflow champion into the SageMaker Model Registry. It creates a model
package group named `predml-cost-forecaster` if needed and marks each new
package `PendingManualApproval`. It does not change MLflow registration,
approve the SageMaker package, or create/update an endpoint. Re-running the
stage for the same MLflow version detects the existing package and skips it.
If a challenger is rejected, the SageMaker step sees the unchanged current
champion; it registers that champion only if it has not yet been mirrored.

An authorized person must change the SageMaker package status to `Approved`
before the EKS API can load it. The API reads the approved package metadata
and model artifact from SageMaker Model Registry and S3, then runs inference
inside its EKS pod; this does not create or invoke a SageMaker endpoint.
Endpoint creation, update, traffic shifting and rollback remain separate
deployment options.

The trigger Jenkins job records the promotion marker before starting
training, waits for the SageMaker execution to finish, and compares the
marker again afterward. This prevents a rejected challenger from triggering
inference. If training fails, stops, or times out, the job stops before
inference. If a new champion was promoted, batch and realtime inference are
started in parallel.

Promoting a model directly in the MLflow UI does not automatically start the
batch inference pipeline. The current trigger is Jenkins, not an MLflow
webhook. The trigger job must be run after the promotion, and the promotion
marker at `models/cost_forecaster/champion_promotion.json` must change. The
marker is written by `05_register_model.py` during the normal training flow;
an alias change made manually in the MLflow UI does not write this marker.
The current trigger job is a training-and-gate job, not a post-promotion
listener; starting it will start another training execution. Therefore, for a
manually promoted model, start the batch inference SageMaker pipeline
manually from the AWS Console. After registering and approving a new SageMaker
package, perform a rolling restart of the EKS API so its pods load the newly
approved package.

### Why MLflow is required for batch inference

Batch inference does not load an arbitrary model file from a fixed S3 path.
`06_batch_inference` first resolves the model version assigned to the MLflow
`cost-forecaster@champion` alias, reads its feature contract and metadata, and
loads the registered model using an MLflow `models:/` URI. It then reads the
offline feature data from S3, scores the configured inference window, and
writes timestamped prediction files below
`output/predictions/batch/`.

When MLflow loads the model, it downloads the model's artifact bundle. The
batch log's `Downloading artifacts: ... 5/5` line reports the files in that
bundle; the exact file list can vary with MLflow and model versions. For this
XGBoost model, the bundle typically includes:

- `model.xgb`: the trained XGBoost model.
- `MLmodel`: MLflow metadata describing the model and its supported flavor.
- `conda.yaml`, `python_env.yaml`, and `requirements.txt`: environment and
  dependency information used to load or reproduce the model.

The `.xgb` artifact belongs to MLflow's model bundle. Separately, stage
`11_register_sagemaker_model` packages the champion as `model.tar.gz` with an
`xgboost-model` file inside, uploads it to S3, and registers that S3 artifact
with SageMaker Model Registry. This SageMaker package does not replace the
MLflow artifact or change which registry batch inference loads from.

S3 stores the datasets, feature files, model artifacts, and prediction
outputs. MLflow stores the experiment and champion state used by training,
registration, and batch inference. Therefore the SageMaker MLflow Tracking
Server must be running and reachable for those pipeline operations. The EKS
realtime API is separate: it needs SageMaker Model Registry read access and
the package artifact in S3, but does not connect to the MLflow tracking server.

### Create the monitoring baseline

The monitoring pipeline compares new predictions with baseline statistics,
which must exist first. Registering SageMaker pipelines also creates the
separate `PredML-Monitoring-Baseline-Pipeline`. After running the Terraform
Jenkins job with `TF_ACTION=apply`, start that baseline pipeline manually once
from the SageMaker Pipelines console. It runs `08_model_monitoring.py baseline`
against the offline feature data and writes the baseline files under
`monitoring/baseline/` in S3. After it succeeds, run
`PredML-Monitoring-Pipeline` for normal drift checks. Do not run baseline
creation on every monitoring execution; refresh it deliberately when the
production model or its reference data changes.

The EKS realtime API loads the newest Approved model package at startup,
validates its feature contract, loads the online features from S3, and serves
prediction and forecast requests from the model artifact in its pod. The
package metadata links it to the MLflow champion version; approving a SageMaker
package controls what the API serves. Batch inference continues to use the
MLflow champion.

### Manual realtime inference deployment with a GUI on EKS

#### Developer and Ops model workflow

MLflow remains the experiment-tracking and developer model workflow. A
production model is traceable in both MLflow and SageMaker Model Registry:
the SageMaker package metadata records its MLflow model version, while the
SageMaker package has its own independent version number.

- Developers can continue using MLflow-based workflows to experiment with
  models and run batch or realtime inference.
- Ops users will use the AWS-hosted UI and do not need direct MLflow access.
- The current Ops realtime flow is UI -> FastAPI on EKS. The API loads the
  approved SageMaker Model Registry artifact from S3 and runs inference in its
  pod without a SageMaker endpoint or MLflow tracking-server connection.
- The target Ops batch flow is UI -> SageMaker batch pipeline, using an
  approved SageMaker model package/version rather than resolving the MLflow
  champion.

The EKS runtime is implemented by the separate `cicd/Jenkinsfile-eks`
pipeline. The FastAPI EKS API loads an Approved package artifact directly from
SageMaker Model Registry/S3; batch inference continues to use the MLflow
champion. Approval-triggered SageMaker endpoint deployment and batch inference
using a SageMaker package have not been implemented. The following section
describes the earlier manual EKS deployment path.

The realtime API exposes these endpoints:

```text
GET  /health
POST /predict
POST /forecast
```

The API listens on port `8000`. This README includes two access patterns:

- The **learning lab** uses an internet-facing ALB restricted to your current
  public IP, so you can access it from your laptop without a VPN. It is still
  internet-facing and does not create a company intranet.
- The **company reference** uses an internal ALB and requires private company
  network connectivity to the VPC.

##### Learning-lab request and network flow

For the no-VPN learning lab, the user-facing request does **not** pass through
the NAT Gateway. The ALB receives inbound HTTPS through the Internet Gateway;
the NAT Gateway is for outbound connections initiated from private subnets.

```text
Browser on your laptop
    | HTTPS to predml.yourdomain.com
    v
Public DNS record
    v
Internet Gateway
    v
Internet-facing ALB in the public subnets
    | HTTPS listener presents the ACM certificate
    | optional Cognito sign-in, then forwards the request
    v
GUI Service (ClusterIP) -> GUI pod in EKS private subnets
    | /api request inside the cluster
    v
API Service (ClusterIP) -> FastAPI pod in EKS private subnets
    v
Response returns through the ALB to the browser
```

The ALB terminates HTTPS using the ACM certificate and forwards traffic to
healthy EKS pod targets; ACM issues/manages the certificate but does not route
requests. The ALB security group should allow HTTPS only from your current
public IP (`/32`), and the target security groups should allow traffic from
the ALB security group. The GUI can call the API through its in-cluster
`ClusterIP` service, so the API does not need a public endpoint.

Outbound traffic is a separate path:

```text
EKS node or pod in a private subnet
    -> private route table (0.0.0.0/0)
    -> NAT Gateway in a public subnet
    -> public route table
    -> Internet Gateway
    -> outbound destination (for example, ECR/S3 or an external AWS endpoint)
```

This NAT route lets private workloads initiate outbound connections without
public IP addresses. It is not an inbound path to the GUI or API. In the
company reference architecture, the ALB is **internal** and users reach it
over company private connectivity instead of through the Internet Gateway.

The following steps describe the company-style private deployment. If you
are doing the no-VPN learning lab from your laptop, use the
**Learning lab: IP-restricted public ALB, no VPN** runbook later in this
README instead.

#### 1. Use the existing realtime API image

The realtime API image is published to the existing `predml-api` ECR
repository by the Jenkins image pipeline. For this application, deploy the
`batchapi-sha-<hash>` image tag; do not create another repository. The EKS
learning-lab pipeline also stores its separate AWS-specific image in this
repository using `eksapi-sha-<hash>`. Confirm that the EKS worker node role or
pod identity can pull from this ECR repository.

#### 2. Prepare the EKS cluster

Use the following private-access design:

1. Create a dedicated VPC with at least two private subnets across Availability
   Zones for EKS nodes and the internal Application Load Balancer (ALB).
   Keep worker nodes in private subnets. Do not expose the application through
   public IP addresses.
2. Make the VPC reachable from the company intranet using the organization's
   existing private network connectivity, such as Direct Connect. End users
   do not need individual AWS Client VPN
   access. Keep the EKS API private where possible; allow administration only
   from the approved corporate network or a controlled admin environment.
3. Use an **internal ALB** for the UI and API. Do not create a Kubernetes
   `Service` of type `LoadBalancer` for the application; expose API/UI
   `ClusterIP` Services through an Ingress managed by AWS Load Balancer
   Controller.
4. Create a private Route 53 hosted-zone record for a name in a domain you
   control, such as `predml.internal.example.com`, and associate the zone with
   the VPC. Company DNS must forward/resolve that private zone for intranet
   users. The HTTPS certificate must cover that exact name; ACM public DNS
   validation can issue a certificate for a publicly registered domain while
   the application's DNS record remains private.
5. Require company identity and Ops authorization. Prefer federating the
   company's identity provider through Cognito (or use an approved OIDC
   provider). If using Cognito-managed users, disable self-service sign-up and
   provision only approved accounts. Pass group/role claims and enforce
   authorization in the API: Ops may run predictions, while HR and other
   authenticated users must be denied. ALB Cognito authentication confirms
   sign-in; it does not by itself enforce application roles.
6. ALB authentication requires HTTPS. If using Cognito with an internal ALB,
   the ALB must reach the Cognito token and user-info endpoints; AWS documents
   NAT as one way to provide this outbound connectivity. This does not make
   the application ALB public.
7. Keep EKS nodes and application Services private. Restrict ALB inbound
   traffic to the company's intranet CIDR ranges, and permit the API Service
   to receive traffic only through the ALB/controller path. Apply
   least-privilege security groups and Kubernetes network policies where
   available. Users outside the corporate network must not have a route to
   the application.

For private-subnet egress, choose either controlled NAT or the required VPC
endpoints. Private EKS nodes need access to ECR APIs and image registries;
ECR image layers are downloaded from S3, so an S3 gateway endpoint is also
needed when using PrivateLink without NAT. Add endpoints for other AWS APIs
the workloads call (for example STS, CloudWatch Logs, and SageMaker) or use
controlled NAT. Configure endpoint security groups and route tables narrowly.

In the AWS Console:

1. Open **EKS** and select the target cluster.
2. Confirm that the cluster has healthy managed nodes or Fargate capacity.
3. Confirm that the cluster is in the same VPC as the ALB subnets.
4. Confirm that the cluster IAM and networking configuration allows:
   - ECR image pulls.
   - S3 access to the project bucket.
   - Access to the approved model-serving endpoint and required S3 data for
     the target Ops path. The current API still needs SageMaker MLflow access.
5. Install or verify the AWS Load Balancer Controller. It is required for
   the Kubernetes `Ingress` resource to create an AWS Application Load
   Balancer.

Create a namespace such as `predml` and deploy the API into it. The existing
files under [`PredML/k8s`](./PredML/k8s) are useful starting points, but the
API deployment must be adapted before use in EKS:

- Replace `predml-local/api:latest` with the immutable ECR image URI.
- Replace local-development PVCs with S3-backed application behavior or
  production storage appropriate for the deployment.
- Do not use the local `http://mlflow:5000` configuration. Configure the
  SageMaker model package group and ensure an Approved package is available.
- Store credentials and sensitive configuration in Kubernetes Secrets or an
  AWS Secrets Manager integration, not in a committed ConfigMap.

#### 3. Configure API runtime settings

Configure the API Deployment with at least:

```text
AWS_REGION=<region>
S3_BUCKET=<terraform-created-bucket>
S3_PREFIX=<optional-prefix>
SAGEMAKER_MODEL_PACKAGE_GROUP=predml-cost-forecaster
```

The API reads approved package metadata from SageMaker Model Registry and
downloads its model artifact from S3. Grant only the required
`sagemaker:ListModelPackages`, `sagemaker:DescribeModelPackage`, and scoped S3
read permissions. It does not need SageMaker MLflow or endpoint invocation
permissions. The pod should not use long-lived AWS access keys.

The API readiness and liveness probes should call:

```text
GET /health
```

Only route traffic to pods that return HTTP 200 from this endpoint. The
response includes the loaded model version, which is useful for confirming
that the pod started with the expected champion.

#### 4. Deploy the API Service

Create a Kubernetes `Service` that selects the API pods and exposes port
`8000` internally:

```text
Service port: 8000
Target port: 8000
Protocol: TCP
Type: ClusterIP
```

Keep the Service as `ClusterIP`; do not create a public LoadBalancer Service.
The application entry point is the internal ALB Ingress.

#### 5. Deploy the GUI application

Build the GUI application and push its image to a separate ECR repository,
for example `predml-ui`. Configure the GUI at build time or runtime with the
internal API URL, such as:

```text
http://predml-api.predml.svc.cluster.local:8000
```

For a browser GUI, serve the GUI and API under one internal hostname where
possible. A GUI web server can proxy an `/api` path to the API's ClusterIP
Service; otherwise use a separate internal API hostname and configure
authentication for it as well. Avoid allowing broad CORS origins.

Deploy the GUI with its own Kubernetes Deployment and ClusterIP Service.
The GUI container should listen on the port configured by its image, commonly
`80` or `8080`. Confirm that the GUI sends:

- `POST /predict` with `product_id`, `region`, and `sales`.
- `POST /forecast` with the required forecast request fields.
- `GET /health` for its own readiness check, if supported.

#### 6. Create the ALB Ingress

Create an `Ingress` using the AWS Load Balancer Controller with:

- Internal scheme; do not expose this ALB to the internet.
- HTTPS listener on port `443`.
- ACM certificate for the private application DNS name.
- Target type `ip` for pod targets.
- A health check path of `/health`.
- Cognito authentication before forwarding every user-facing UI/API route.
  Keep `/health` probes on the target group, which check targets directly.
- A rule routing UI/API traffic to the appropriate ClusterIP Services. ALB
  path rules do not rewrite paths; use a GUI reverse proxy or an internal API
  hostname if the API routes need to remain `/health`, `/predict`, and
  `/forecast`.

The exact Ingress annotations depend on the installed AWS Load Balancer
Controller version. Verify that the ALB target group reports the API and GUI
targets as **healthy** before testing from a browser. Restrict the ALB
security group inbound rules to company intranet CIDRs and allow the
worker/pod security groups to receive traffic only from the ALB security
group. Do not expose a bypass route directly to the Services or pods.

#### 7. Configure authenticated private access

Use both the company-network boundary and identity/role checks:

1. Route the company intranet to the VPC through existing private connectivity
   such as Direct Connect. Do not create a public
   route to the ALB. Individual users do not need AWS Client VPN if they are
   already on the trusted company network.
2. Prefer company SSO through a corporate identity provider federated to
   Cognito (or an approved OIDC provider). If managing users in Cognito,
   disable self-service sign-up and provision only approved users.
3. Enforce role authorization in FastAPI/backend using trusted identity/group
   claims: allow the Ops role to perform prediction actions and deny HR or
   other groups. Do not rely on ALB authentication alone for this decision.
4. Configure the Cognito app client for the ALB authentication flow and add
   the HTTPS callback URL `https://<private-app-hostname>/oauth2/idpresponse`.
   Configure the Cognito domain and sign-out URL as well. ALB
   `authenticate-cognito` actions are supported on HTTPS listeners; follow
   the [AWS ALB authentication guide](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/listener-authenticate-users.html)
   when configuring the listener and app client.
5. On the ALB HTTPS listener, put the Cognito authenticate action before the
   forward action for every UI/API route. Do not leave an unauthenticated
   listener rule or public hostname that reaches the same targets.
6. Keep the ALB internal and publish only a private Route 53 record that
   corporate DNS can resolve. The user's browser must be on the company
   intranet to resolve and reach it.
7. For an internal ALB using Cognito, provide outbound connectivity from the
   ALB subnets to Cognito's token and user-info endpoints. AWS documents NAT
   as one way to provide this egress. This does not make the ALB public.
8. Test from an Ops user on the company network, an HR user on the company
   network, and a device outside the company network. Ops should authenticate
   and be authorized; HR should be denied by role checks; the outside device
   should not be able to reach the internal ALB. Confirm API routes enforce
   the same authorization as the UI.

#### 8. Configure Route 53

After the Ingress creates the internal ALB:

1. Copy the ALB DNS name from the Ingress status or the EC2 **Load
   Balancers** page.
2. Open **Route 53** and select the private hosted zone associated with the
   VPC.
3. Create an **A** record with **Alias** enabled.
4. Select the Application Load Balancer as the alias target.
5. Point a private name, for example `predml.internal.example.com`, to the
   internal ALB.
6. Confirm company-network clients can resolve the private name and open its
   HTTPS URL; public DNS must not resolve the application to a public ALB.

The ACM certificate must cover the private Route 53 name. If the GUI and API
use separate hostnames, create private DNS records and ensure each hostname's
ALB route requires Cognito authentication. The ALB must be able to reach
Cognito's token and user-info endpoints; see AWS's
[internal ALB authentication connectivity guidance](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/listener-authenticate-users.html).

#### 9. Validate authenticated realtime inference from the GUI

Validate in this order:

1. Open `https://<route53-name>/health` or the API health path routed by the
   ALB.
2. Confirm that the response reports the expected champion model version.
3. Open the GUI and submit a prediction request.
4. Confirm that the GUI receives the `predicted_cost`, `model_version`, and
   feature metadata from `/predict`.
5. Test a forecast request through `/forecast`.
6. Check EKS pod logs, ALB target health, and CloudWatch logs if a request
   fails.

When a new model is promoted, restart or roll out the API Deployment if the
application only loads the champion during startup. Then repeat the health
check and confirm that all ready pods report the new model version. Keep the
old image tag available for a quick Deployment rollback.

### FastAPI versus a SageMaker real-time endpoint

Enterprise systems commonly use FastAPI and SageMaker together, but they
serve different purposes. SageMaker is typically used for training,
processing, model registration, and optionally managed model hosting.
FastAPI is typically used for the application API, request validation,
authentication, business logic, and orchestration of several backend
services.

This project’s current implementation and target Ops architecture are:

```text
Current:
SageMaker training -> MLflow experiments/champion -> SageMaker Model Registry
Batch inference -> MLflow champion
EKS FastAPI -> approved SageMaker Model Registry artifact in S3

Target Ops:
SageMaker Model Registry -> manual approval -> EKS API rollout
Ops UI -> FastAPI on EKS -> approved model loaded in the API pod
Ops UI -> batch pipeline using approved SageMaker model package
Optional future: SageMaker real-time endpoint serving
```

MLflow remains available for experiment tracking and developer workflows.
For Ops, SageMaker Model Registry approval is intended to control which
model version is served. Keep the model lineage between registries through
the recorded MLflow version; the MLflow version and SageMaker package version
are separate identifiers.

The target endpoint-backed realtime flow is:

```text
GUI
  |
  v
ALB / API layer
  |
  v
FastAPI on EKS
  |
  v
SageMaker real-time endpoint
  |
  v
Model
```

Endpoint deployment after approval, FastAPI-to-endpoint invocation,
UI-triggered batch execution, and Terraform provisioning for EKS/UI are
future work. The Jenkins parameter named
`PredML-Realtime-Inference-Pipeline` is not currently a registered SageMaker
hosted endpoint or deployment pipeline.

The monitoring and rollback pipelines are separate from this promotion flow.
Monitoring can be run against the generated data and rollback is an explicit
operation; neither is automatically started by the trigger job.

SageMaker training and batch inference pipeline definitions must pass the
Terraform output `mlflow_tracking_server_arn` to their AWS containers as
`MLFLOW_TRACKING_URI`.
The AWS `sagemaker-mlflow` plugin uses the tracking-server ARN for SigV4
authentication; the HTTPS tracking URL alone is not sufficient. The AWS stage
code rejects a missing URI, so runs cannot silently use a local MLflow store
inside a container. The EKS realtime API is not one of these MLflow-backed
containers: it reads the approved SageMaker package metadata and model artifact
from SageMaker Model Registry/S3.

The Terraform Jenkins pipeline registers or updates the SageMaker pipeline
definitions after a successful `apply`: training, batch inference, monitoring,
rollback, and the one-time monitoring-baseline pipeline. Their definitions
are generated by
[`PredML/AWS/pipelines/register_pipelines.py`](./PredML/AWS/pipelines/register_pipelines.py)
and use the Terraform-created SageMaker execution role, ECR batch image, S3
bucket, and MLflow tracking-server URI.

EventBridge schedules are currently disabled to avoid unattended SageMaker
executions and AWS costs. Inference is triggered by the champion-promotion
Jenkins job instead. Re-enable the EventBridge module in
[`PredML/AWS/terraform/main.tf`](./PredML/AWS/terraform/main.tf) when scheduled
execution is needed.

[`cicd/Jenkinsfile.terraform`](./cicd/Jenkinsfile.terraform) supports:

- Terraform validation and planning
- Manual approval before apply
- Manual approval before destroy
- S3 remote state initialization

Configure AWS credentials in Jenkins using credential IDs rather than putting
keys in a Jenkinsfile.

The reusable Jenkins agent image and WSL Docker socket setup are documented in
[`cicd/README.md`](./cicd/README.md).

## Kubernetes

Kubernetes manifests for batch jobs, scheduled monitoring, MLflow, and related
services are under [`PredML/k8s`](./PredML/k8s). Review the manifests and
namespace configuration before applying them to a cluster.

## Security and generated files

Do not commit:

- `.venv` or any other Python virtual-environment directory
- `.env` files, AWS credentials, Terraform variable files, or state files
- private keys, certificates, local model files, datasets, or MLflow runs
- generated caches, predictions, and monitoring artifacts

The root [`.gitignore`](./.gitignore) excludes these files. Before pushing,
check the staged file list:

```powershell
git status --short
git diff --cached --name-only
```

If a secret was committed previously, remove it from the repository history
and rotate the credential; adding it to `.gitignore` does not remove it from
Git history.


##### Learning lab: IP-restricted public ALB, no VPN #####

Here are the complete step-by-step instructions for your no-VPN learning
setup. This simulates one network boundary by allowing only your current
public IP to reach the ALB. It is **not** a company intranet: the ALB remains
internet-facing. Cognito sign-in and API authorization are additional,
separate controls.

The existing API image is already in the Terraform-created `predml-api` ECR
repository. For the AWS-specific API used by this EKS learning lab, select the
`eksapi-sha-<hash>` tag. **Do not create another ECR repository.** The
`Jenkinsfile-eks` pipeline checks for this content-based tag and only builds
and pushes when the EKS API build inputs have changed.

The EKS cluster, NAT Gateway, and ALB can consume your remaining AWS credits
while running. Create them only when ready to work through the setup, monitor
the AWS Billing console, and follow the cleanup section when finished.

#### Phase 1 — Create or verify the VPC

If you already created the VPC, verify that it has the required subnets and
routes; do not create a duplicate.

1. In the AWS Console, open **VPC** → **Create VPC** → **VPC and more**.
2. Set the name to `predml-learning-vpc` and IPv4 CIDR to `10.0.0.0/16`.
   This is a common learning range, not a special AWS-required range. Use it
   only if it does not overlap another VPC or network you may connect later.
3. Select two Availability Zones and two public plus two private subnets. For
   example, use these non-overlapping `/24` subnets within the `/16`:

   | Subnet | Availability Zone | IPv4 CIDR | Purpose |
   |---|---|---|---|
   | Public A | AZ 1 | `10.0.0.0/24` | Internet-facing ALB and NAT |
   | Public B | AZ 2 | `10.0.1.0/24` | Internet-facing ALB |
   | Private A | AZ 1 | `10.0.10.0/24` | EKS worker nodes |
   | Private B | AZ 2 | `10.0.11.0/24` | EKS worker nodes |

   In the **VPC and more** wizard, set **Number of public subnets** to `2`,
   **Number of private subnets** to `2`, and set the subnet CIDR blocks to
   these ranges (or choose other unused `/24`s within the VPC CIDR). The ALB
   will use the two public subnets; keep EKS worker nodes in the private
   subnets.
4. In the **NAT gateways** setting, choose **In 1 AZ** (not **None** and not
   **1 per AZ**). This tells the wizard to create one NAT Gateway in one of
   the public subnets. It is a single-AZ lab design: private subnets in the
   other AZ will also send outbound traffic through that gateway, so this
   saves the cost of a second gateway but is less resilient and may add
   cross-AZ data charges. NAT Gateways still have hourly and data-processing
   charges. The wizard should create an Internet Gateway, public and private
   route tables, and the NAT Gateway, and route the private subnets through
   it. Review the estimated costs before clicking **Create VPC**. You do not
   need to create a NAT Gateway separately if the wizard creates it.
5. Click **Create VPC** and wait for it to finish. The wizard creates the
   subnets and route-table associations; you do not need to create duplicate
   route tables if those resources appear.
6. In **VPC** → **Your VPCs**, select `predml-learning-vpc` → **Actions** →
   **Edit VPC settings**. Keep **Enable DNS resolution** checked and check
   **Enable DNS hostnames**, then save. The attached screenshot is this
   settings page: the name is set correctly, DNS resolution is checked, and
   DNS hostnames still needs to be checked. This page does not create subnets
   or edit the VPC CIDR.
7. In **Subnets**, verify the four subnet CIDRs and AZs. Select each public
   subnet → **Actions** → **Edit subnet settings** → enable **Enable
   auto-assign public IPv4 address**. Do not enable public IPv4 assignment on
   the private EKS subnets.
8. Tag both public subnets with `kubernetes.io/role/elb = 1` so the AWS Load
   Balancer Controller can discover subnets for the internet-facing ALB.

##### If the VPC already has subnets but no NAT Gateway

Do not recreate the VPC or its subnets. If, like the example in this guide,
all four subnets currently use one route table that has only the `local`
route, create an Internet Gateway and two new route tables, then associate
each subnet with the correct table. A route table's `local` route is normal
and must remain; add the routes below in addition to it.

1. In **VPC** → **Internet gateways**, choose **Create internet gateway**.
   Name it `predml-learning-igw` (optional), create it, then select it and
   choose **Actions** → **Attach to a VPC** → `predml-learning-vpc`. An
   Internet Gateway attached to your default VPC cannot be shared; leave it
   attached to the default VPC.
2. In **VPC** → **Route tables**, choose **Create route table**. Create
   `predml-public-rt` in `predml-learning-vpc` and create
   `predml-private-rt` in the same VPC. Keep the automatic VPC `local` route
   in each table.
3. Configure the public table: select `predml-public-rt` → **Routes** →
   **Edit routes** → **Add route**. Set destination to `0.0.0.0/0`, target
   to the Internet Gateway attached in step 1, and save.
4. Associate the public subnets: in `predml-public-rt` → **Subnet
   associations** → **Edit subnet associations**, select **Public A** and
   **Public B**, then save.
5. Associate the private subnets: in `predml-private-rt` → **Subnet
   associations** → **Edit subnet associations**, select **Private A** and
   **Private B**, then save. Do not add an Internet Gateway route to this
   private table. Keep public IPv4 auto-assignment disabled on private
   subnets.
6. Create the NAT Gateway only after the Internet Gateway is attached and
   Public A uses `predml-public-rt`. In **VPC** → **NAT gateways** → **Create
   NAT gateway**, enter a name such as `predml-learning-nat`, choose
   **Zonal**, select **Public A**, choose **Public** connectivity, and
   allocate or select an unused Elastic IP. Create it and wait until its
   state is **Available**. Do not use a previous NAT Gateway that has state
   **Failed**. NAT Gateway hourly and data-processing charges apply.
7. Configure private outbound traffic: select `predml-private-rt` → **Routes**
   → **Edit routes** → **Add route**. Set destination to `0.0.0.0/0`, target
   to the new NAT Gateway, and save. Both private subnets can use this one
   NAT Gateway for this single-AZ lab design.
8. Follow **Verify the route tables** below. Confirm Public A/B use the
   public table and Private A/B use the private table before proceeding.

##### If the VPC already exists but has no subnets or routes

The VPC's CIDR is chosen at creation and is not changed on **Edit VPC
settings**. First check **Your VPCs** → select the VPC → **CIDRs** to confirm
it is `10.0.0.0/16` (or another suitable non-overlapping range). If the VPC
was created with the **VPC only** option and has no subnets, either recreate
that empty VPC with **VPC and more**, or create the network components
manually. These steps are only for a VPC that is missing those components;
skip components that already exist:

1. Open **Subnets** → **Create subnet**. Select the existing VPC and create
   four subnets in two AZs using the CIDR plan above.
2. Open **Internet gateways** → **Create internet gateway**, then attach it
   to this VPC.
3. Open **Route tables** → **Create route table** twice: name one
   `predml-public-rt` and one `predml-private-rt`, both in this VPC.
4. Select `predml-public-rt` → **Routes** → **Edit routes** → add
   destination `0.0.0.0/0` with target the attached **Internet Gateway**.
   Under **Subnet associations**, associate both public subnets.
5. Allocate an Elastic IP, then open **NAT gateways** → **Create NAT
   gateway**. Place it in **Public A**, select the Elastic IP, and wait until
   its state is **Available**. NAT Gateway costs apply while it exists.
6. Select `predml-private-rt` → **Routes** → **Edit routes** → add
   destination `0.0.0.0/0` with target the NAT Gateway. Associate both
   private subnets. This lets private nodes reach ECR and AWS APIs without
   assigning them public IP addresses.
7. Add the public ALB subnet tags in step 8 above. Do not tag these public
   subnets as internal-ALB subnets.

##### Verify the route tables

Open **VPC** → **Route tables** and verify:

- The public route table has the VPC `local` route and `0.0.0.0/0` to the
  Internet Gateway; both public subnets are associated with it.
- The private route table has the VPC `local` route and `0.0.0.0/0` to the
  NAT Gateway; both private subnets are associated with it.
- The NAT Gateway is in a public subnet and is **Available**.
- EKS nodes remain in private subnets without public IPv4 addresses. The ALB
  uses the public subnets and is restricted to your current public IP in its
  security group later in this guide.

#### Phase 2 — Create the EKS cluster

1. Open **EKS** → **Clusters** → **Create cluster**.
2. Choose a cluster name such as `predml-learning-eks` and a currently
   supported Kubernetes version. Create/select the cluster IAM role using
   the AWS-recommended EKS cluster permissions.
3. Select the VPC from Phase 1 and its private subnets in at least two AZs.
4. For the Kubernetes API endpoint, enable public access only if you need to
   administer the cluster directly from your laptop. Restrict its allowed
   CIDR to your current public IP `/32`; do not use `0.0.0.0/0`. Keep private
   endpoint access enabled for workloads inside the VPC.
5. Create the cluster and wait for status **Active**.

#### Phase 3 — Add a small private node group

1. Open the cluster → **Compute** → **Add node group**.
2. Select private subnets and create/select a node IAM role with the
   AWS-recommended EKS worker-node, VPC CNI, and ECR read-only permissions.
3. For a small lab, choose a low-cost instance type compatible with the
   application and set minimum `1`, desired `1`, maximum `1`. Check current
   instance pricing and availability for your Region before creating it.
4. Create the node group. Wait for the node to become **Ready**.
5. If the node cannot pull ECR images, check its NAT route, security groups,
   and ECR/S3 access before proceeding.

#### Phase 4 — Use the existing API image; do not push another image

1. Open **ECR** → **Repositories** → `predml-api` → **Images**.
2. Choose the `batchapi-sha-<hash>` tag for the main realtime API and copy the
   full image URI. The separate EKS learning-lab API image uses the
   `eksapi-sha-<hash>` tag. Do not select `latest` for a controlled deployment.
3. Confirm the node role can pull that image. No `docker build`, `docker tag`,
   `docker push`, or new ECR repository is needed for this setup.
4. Adapt the existing API Deployment and `ClusterIP` Service under
   [`PredML/k8s`](./PredML/k8s): use the selected image, namespace `predml`,
   container/service port `8000`, and readiness/liveness checks at
   `GET /health`.
5. Configure the API's current runtime settings (`AWS_REGION`, `S3_BUCKET`,
   and `SAGEMAKER_MODEL_PACKAGE_GROUP`) and least-privilege pod IAM. The EKS
   API loads the newest Approved model package artifact into the pod; it does
   not require the MLflow tracking server or a SageMaker endpoint.

#### Phase 5 — Install the AWS Load Balancer Controller

1. From a terminal with AWS credentials and network access to the EKS API,
   configure `kubectl` for the cluster:

       aws eks update-kubeconfig --region <region> --name predml-learning-eks

2. Follow the current AWS EKS guide to install the AWS Load Balancer
   Controller. Create its IAM role and service-account association using the
   recommended controller policy and EKS Pod Identity or IRSA. Do not use
   the controller install command without its IAM setup.
3. Verify the controller pods are healthy and create the app namespace:

       kubectl create namespace predml

#### Phase 6 — Configure Cognito sign-in and HTTPS

1. Choose a DNS name in a domain you control, for example
   `predml.yourdomain.com`. An HTTPS certificate cannot be issued for the
   AWS-generated ALB DNS name itself.
2. In **ACM** in the same Region as the ALB, request a public certificate for
   the chosen hostname and complete DNS validation. Wait for **Issued**.
3. In **Cognito**, create a user pool and app client for ALB authentication.
   Disable self-service sign-up; create only your test users. Configure the
   authorization-code flow and `openid` scope.
4. Add the HTTPS callback URL
   `https://predml.yourdomain.com/oauth2/idpresponse` and sign-out URL
   `https://predml.yourdomain.com`. Record the user-pool ARN, app-client ID,
   and Cognito domain.
5. Confirm the ALB subnets can reach Cognito's token and user-info endpoints.
   The NAT Gateway can provide outbound access; the app ALB is still
   internet-facing regardless of this egress setting.

#### Phase 7 — Restrict the ALB to your current public IP

1. Find your current public IPv4 address. It must be the address AWS sees
   when you access the internet, not your laptop's private Wi-Fi address.
2. In **EC2** → **Security Groups**, create a security group in the VPC for
   the ALB. Add one inbound rule: HTTPS, TCP `443`, source
   `<your-public-ip>/32`. Do not add `0.0.0.0/0`.
3. If your ISP changes your public IP, update this source CIDR before testing.
   An IP allowlist reduces exposure but does not make the ALB private.

#### Phase 8 — Deploy API/GUI and create an HTTPS Ingress

1. Apply the API Deployment and `ClusterIP` Service from Phase 4. Deploy the
   GUI as a separate Deployment and `ClusterIP` Service when a GUI image is
   available; the API image is not the GUI.
2. Create an Ingress handled by the AWS Load Balancer Controller. Configure:
   - ALB scheme `internet-facing` and target type `ip`.
   - The ALB security group from Phase 7.
   - HTTPS listener on port `443` and the ACM certificate from Phase 6.
   - Cognito authentication before forwarding every user-facing route.
   - Routes to the GUI and API services. Use a GUI reverse proxy for `/api`
     or a separate authenticated API hostname.
3. Apply the manifests and wait for the Ingress to receive an ALB hostname.
   Confirm target groups are healthy.
4. In your public DNS provider or Route 53 public hosted zone, create a
   record for `predml.yourdomain.com` pointing to the ALB. Confirm the
   Cognito callback and sign-out URLs exactly match the HTTPS hostname.

#### Phase 9 — Add department authorization before allowing predictions

Cognito login only authenticates a user. The ALB does not automatically
restrict prediction access to a Cognito group. The API must verify trusted
identity data and enforce that only the allowed department can call
`/predict` and `/forecast`.

The current API does not implement this Ops/department authorization. Do not
copy the old example middleware that only base64-decodes
`x-amzn-oidc-data`; decoding a token does not verify its signature or claims.
Implement and test authorization using verified ALB-signed identity data or
independently validated identity-provider tokens before granting users
prediction access.

#### Phase 10 — Test and clean up

1. From your laptop, open `https://predml.yourdomain.com` and verify Cognito
   sign-in works.
2. Verify `/health` and the expected model version. Only test prediction
   authorization after the API's trusted-claim validation is implemented.
3. Change networks or use a device with a different public IP; verify that
   the ALB security group blocks it.
4. When finished, delete the Ingress first and wait for its ALB to be removed.
   Then delete the workloads, node group, EKS cluster, NAT Gateway, and other
   lab resources you no longer need. Check the AWS Billing console for
   remaining billable resources. EKS and NAT charges continue even when
   application traffic is idle.

This IP-restricted public ALB is the **learning path**, not the company
intranet architecture. The separate company-only reference follows.

##### Historical sample — do not use for PredML #####

The old sample below uses a generic FastAPI image, HTTP, and unverified
department middleware. It is retained only as historical context. Do not
follow or copy its commands; use the learning steps above instead.

<details>
<summary>Show the obsolete sample (not recommended)</summary>

Phase 1 — Create a Dedicated VPC
Go to VPC Console → Create VPC
Select VPC and more
Set:
Name tag: fastapi-vpc
IPv4 CIDR: 10.0.0.0/16
Availability Zones: 2
Public subnets: 2
Private subnets: 2
NAT Gateways: 1 per AZ (or In 1 AZ to save cost)
Click Create VPC and wait for it to complete
Tag your subnets (required for EKS to find them):

Each public subnet → Add tag: kubernetes.io/role/elb = 1
Each private subnet → Add tag: kubernetes.io/role/internal-elb = 1
Phase 2 — Request a Free HTTPS Certificate (ACM)
Do this early because DNS validation takes a few minutes.

Go to ACM → Request Certificate
Choose Request a public certificate
Enter your domain name (e.g. app.yourdomain.com)
Choose DNS validation
Click Request → then add the CNAME record shown to your DNS provider
Wait until status shows Issued — copy the Certificate ARN
Phase 3 — Create the EKS Cluster
You are already on the EKS Clusters page  — click Create cluster.

Cluster configuration:

Name: fastapi-cluster
Kubernetes version: latest stable (e.g. 1.31)
Cluster IAM role: Create new role → attach AmazonEKSClusterPolicy
Networking:

VPC: select fastapi-vpc
Subnets: select your private subnets
Cluster endpoint access: Public and private
Click Create and wait ~10 minutes for status to show Active.

Phase 4 — Add a Node Group
Open fastapi-cluster → Compute tab → Add node group
Name: fastapi-nodes
Node IAM role: Create new role → attach these 3 policies:
AmazonEKSWorkerNodePolicy
AmazonEC2ContainerRegistryReadOnly
AmazonEKS_CNI_Policy
Instance type: t3.medium
Scaling:
Minimum: 1
Desired: 2
Maximum: 3
Subnets: select your private subnets
Click Create and wait for nodes to show Active
Phase 5 — Create ECR Repository & Push Your Image
Go to ECR → Create repository
Name: fastapi-app → click Create
Open the repo → click View push commands and run them on your machine:
# Authenticate Docker to ECR
aws ecr get-login-password --region ap-southeast-2 | \
  docker login --username AWS --password-stdin \
  <account-id>.dkr.ecr.ap-southeast-2.amazonaws.com

# Build your image
docker build -t fastapi-app .

# Tag it
docker tag fastapi-app:latest \
  <account-id>.dkr.ecr.ap-southeast-2.amazonaws.com/fastapi-app:latest

# Push it
docker push \
  <account-id>.dkr.ecr.ap-southeast-2.amazonaws.com/fastapi-app:latest

Run in CloudShell
Phase 6 — Set Up Cognito User Pool
Go to Cognito → Create user pool
Sign-in options: Email
Keep password policy defaults (or tighten as needed)
App client name: fastapi-client
Callback URL: https://app.yourdomain.com/oauth2/idpresponse
Sign-out URL: https://app.yourdomain.com
OAuth grant type: Authorization code grant
Scopes: openid, email, profile
Hosted UI domain: choose a prefix e.g. fastapi-auth
Click Create user pool
Note down:

User Pool ID (e.g. ap-southeast-2_XXXXXXX)
App Client ID
Cognito domain (e.g. fastapi-auth.auth.ap-southeast-2.amazoncognito.com)
Phase 7 — Deploy to EKS
Configure kubectl on your machine:

aws eks update-kubeconfig --region ap-southeast-2 --name fastapi-cluster

Run in CloudShell
Install AWS Load Balancer Controller:

helm repo add eks https://aws.github.io/eks-charts
helm repo update

helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName=fastapi-cluster \
  --set serviceAccountName=aws-load-balancer-controller

Run in CloudShell
deployment.yaml:

apiVersion: apps/v1
kind: Deployment
metadata:
  name: fastapi-app
spec:
  replicas: 2
  selector:
    matchLabels:
      app: fastapi
  template:
    metadata:
      labels:
        app: fastapi
    spec:
      containers:
      - name: fastapi
        image: <account-id>.dkr.ecr.ap-southeast-2.amazonaws.com/fastapi-app:latest
        ports:
        - containerPort: 8000

service.yaml:

apiVersion: v1
kind: Service
metadata:
  name: fastapi-service
spec:
  type: ClusterIP
  selector:
    app: fastapi
  ports:
  - port: 80
    targetPort: 8000

ingress.yaml (replace the placeholders):

apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: fastapi-ingress
  annotations:
    kubernetes.io/ingress.class: alb
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/auth-type: cognito
    alb.ingress.kubernetes.io/auth-idp-cognito: |
      {
        "UserPoolArn": "arn:aws:cognito-idp:ap-southeast-2:<account-id>:userpool/<user-pool-id>",
        "UserPoolClientId": "<app-client-id>",
        "UserPoolDomain": "fastapi-auth"
      }
    alb.ingress.kubernetes.io/auth-on-unauthenticated-request: authenticate
    alb.ingress.kubernetes.io/auth-scope: "openid email profile"
    alb.ingress.kubernetes.io/auth-session-cookie: AWSELBAuthSessionCookie
    alb.ingress.kubernetes.io/auth-session-timeout: "3600"
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTPS": 443}]'
    alb.ingress.kubernetes.io/certificate-arn: "<your-acm-certificate-arn>"
spec:
  rules:
  - host: app.yourdomain.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: fastapi-service
            port:
              number: 80

Apply all manifests:

kubectl apply -f deployment.yaml
kubectl apply -f service.yaml
kubectl apply -f ingress.yaml

# Watch until ALB is provisioned (takes 2-3 mins)
kubectl get ingress fastapi-ingress --watch

Run in CloudShell
Phase 8 — Point Your Domain to the ALB
Copy the ALB DNS name from kubectl get ingress fastapi-ingress
Go to your DNS provider (or Route 53 )
Add a CNAME record: app.yourdomain.com → <alb-dns-name>
Phase 9 — Add Users
Go to Cognito → Your User Pool → Users
Click Create user
Enter email + temporary password
User will be prompted to set a new password on first login
Quick Reference — Placeholders to replace
Placeholder	Where to find it
<account-id>	Top right of AWS Console
<user-pool-id>	Cognito → Your user pool → Overview tab
<app-client-id>	Cognito → Your user pool → App clients tab
<your-acm-certificate-arn>	ACM → Certificates list
app.yourdomain.com	Your own domain name

</details>


##### Company reference: internal ALB and department-level authorization #####

This is the separate target design for a company environment. The application
is reachable only from the company intranet, and only the authorized Ops
department can run predictions. No individual user VPN is required, but the
company network must have private connectivity and DNS resolution to the VPC.

Important current-state note: the `predml-api` image is already published to
ECR by the existing build pipeline. Do not create a separate `fastapi-app`
repository or rebuild/push the image unless the API code changes. Select the
immutable `predml-api:batchapi-sha-<hash>` image tag that Jenkins already
pushed.
The API currently does not enforce department authorization; the secure
authorization implementation and its tests are still required before Ops use.

Company deployment reference:

1. Connect the company network to the AWS VPC through approved private
   connectivity, and configure routes and DNS forwarding.
2. Keep EKS worker nodes private and use an **internal ALB**. Do not expose
   the application ALB to the public internet.
3. Use company SSO (federated through Cognito or an approved OIDC provider)
   and HTTPS. Authentication confirms who signed in; the API must separately
   verify trusted identity claims and authorize Ops while denying HR.
4. Deploy the existing immutable `predml-api:batchapi-sha-<hash>` image tag;
   Jenkins only pushes a new batch API image when its build inputs change.
   Deploy the GUI separately when available.
5. Before Ops access, implement and test the API authorization. The current
   API does not enforce the department restriction.

The learning lab above is different: it uses an internet-facing ALB restricted
to your current public IP. Do not treat that IP allowlist as an internal ALB
or company intranet.

<details>
<summary>Archived setup notes (obsolete; do not follow)</summary>

Before starting: this guide assumes you can connect the AWS VPC to a real
company network and have the company's network/DNS team available. An internal
ALB is not reachable from an ordinary home or public internet connection.
Creating a security-group allowlist for one home IP does not make an
internet-facing ALB an intranet application. If you do not yet have private
company-to-VPC connectivity, pause before deploying the ALB and arrange that
network path first.

The obsolete steps below are retained only for history and are not the
company reference. Use the concise company deployment reference above.

Phase 1 — Create a Dedicated VPC
Go to VPC Console → Create VPC
Select VPC and more
Set:
Name tag: fastapi-vpc
IPv4 CIDR: 10.0.0.0/16
Availability Zones: 2
Public subnets: 2
Private subnets: 2
NAT Gateways: In 1 AZ (saves cost)
Click Create VPC and wait to complete
Tag your subnets (required for EKS):

Each public subnet → Add tag: kubernetes.io/role/elb = 1
Each private subnet → Add tag: kubernetes.io/role/internal-elb = 1
Phase 2 — Create EKS Cluster
You are already on the EKS Clusters page  — click Create cluster.

Cluster configuration:

Name: fastapi-cluster
Kubernetes version: latest stable (e.g. 1.31)
Cluster IAM role: Create new role → attach AmazonEKSClusterPolicy
Networking:

VPC: fastapi-vpc
Subnets: select your private subnets
Cluster endpoint access: Public and private
Click Create — wait ~10 minutes for status Active.

Phase 3 — Add a Node Group
Open fastapi-cluster → Compute tab → Add node group
Set:
Name: fastapi-nodes
Node IAM role: Create new role → attach these 3 policies:
AmazonEKSWorkerNodePolicy
AmazonEC2ContainerRegistryReadOnly
AmazonEKS_CNI_Policy
Instance type: t3.small (cost saving for learning)
Scaling: Min 1, Desired 1, Max 2
Subnets: select your private subnets
Click Create
Phase 4 — Create ECR Repository & Push Image
Go to ECR → Create repository
Name: fastapi-app → click Create
Dockerfile for your FastAPI app:

FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt
COPY . .
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]

Push commands (run on your machine):

# Authenticate Docker to ECR
aws ecr get-login-password --region ap-southeast-2 | \
  docker login --username AWS --password-stdin \
  <account-id>.dkr.ecr.ap-southeast-2.amazonaws.com

# Build, tag and push
docker build -t fastapi-app .
docker tag fastapi-app:latest \
  <account-id>.dkr.ecr.ap-southeast-2.amazonaws.com/fastapi-app:latest
docker push \
  <account-id>.dkr.ecr.ap-southeast-2.amazonaws.com/fastapi-app:latest

Run in CloudShell
Phase 5 — Set Up Cognito User Pool
Go to Cognito → Create user pool
Sign-in options: Email
App client name: fastapi-client
Callback URL: https://<alb-dns-name>/oauth2/idpresponse (fill in after Phase 7)
Sign-out URL: https://<alb-dns-name>
OAuth grant type: Authorization code grant
Scopes: openid, email, profile
Hosted UI domain prefix: fastapi-auth-<yourname> (must be globally unique)
Click Create user pool
Note down:

User Pool ID
App Client ID
Cognito domain
Create Department Group
Open your user pool → Groups tab → Create group
Group name: dept-engineering (or your department name)
Click Create
Add Users to the Group
Go to Users tab → Create user → enter email + temp password
Open the user → Add user to group → select dept-engineering
Repeat for all department users
Phase 6 — Create ALB Security Group (Replaces VPN)
This restricts access to your IP only — simulates company network restriction.

Go to EC2 → Security Groups → Create
Set:
Name: fastapi-alb-sg
VPC: fastapi-vpc
Inbound rule:
Type: HTTPS (port 443)
Source: My IP ← console auto-fills your current IP
Click Create security group
Phase 7 — Deploy to EKS
Configure kubectl:

aws eks update-kubeconfig --region ap-southeast-2 --name fastapi-cluster

Run in CloudShell
Install AWS Load Balancer Controller:

helm repo add eks https://aws.github.io/eks-charts
helm repo update

helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName=fastapi-cluster \
  --set serviceAccountName=aws-load-balancer-controller

Run in CloudShell
deployment.yaml:

apiVersion: apps/v1
kind: Deployment
metadata:
  name: fastapi-app
spec:
  replicas: 1
  selector:
    matchLabels:
      app: fastapi
  template:
    metadata:
      labels:
        app: fastapi
    spec:
      containers:
      - name: fastapi
        image: <account-id>.dkr.ecr.ap-southeast-2.amazonaws.com/fastapi-app:latest
        ports:
        - containerPort: 8000

service.yaml:

apiVersion: v1
kind: Service
metadata:
  name: fastapi-service
spec:
  type: ClusterIP
  selector:
    app: fastapi
  ports:
  - port: 80
    targetPort: 8000

ingress.yaml:

apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: fastapi-ingress
  annotations:
    kubernetes.io/ingress.class: alb
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/security-groups: <fastapi-alb-sg-id>   # ← your SG ID
    alb.ingress.kubernetes.io/inbound-cidrs: "<your-home-ip>/32"     # ← your IP
    alb.ingress.kubernetes.io/auth-type: cognito
    alb.ingress.kubernetes.io/auth-idp-cognito: |
      {
        "UserPoolArn": "arn:aws:cognito-idp:ap-southeast-2:<account-id>:userpool/<user-pool-id>",
        "UserPoolClientId": "<app-client-id>",
        "UserPoolDomain": "fastapi-auth-<yourname>"
      }
    alb.ingress.kubernetes.io/auth-on-unauthenticated-request: authenticate
    alb.ingress.kubernetes.io/auth-scope: "openid email profile"
    alb.ingress.kubernetes.io/auth-session-cookie: AWSELBAuthSessionCookie
    alb.ingress.kubernetes.io/auth-session-timeout: "3600"
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTP": 80}]'         # ← HTTP to save ACM cost
spec:
  rules:
  - http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: fastapi-service
            port:
              number: 80

Apply everything:

kubectl apply -f deployment.yaml
kubectl apply -f service.yaml
kubectl apply -f ingress.yaml

# Get ALB DNS (takes 2-3 mins to provision)
kubectl get ingress fastapi-ingress --watch

Run in CloudShell
Phase 8 — Update Cognito Callback URL
Once you have the ALB DNS name from Phase 7:

Go to Cognito → Your User Pool → App clients
Open fastapi-client → Edit
Update:
Callback URL: http://<alb-dns-name>/oauth2/idpresponse
Sign-out URL: http://<alb-dns-name>
Save
Phase 9 — Add Department Check in FastAPI
Add this to your main.py to block users not in the department group:

from fastapi import FastAPI, Request, HTTPException
import json, base64

app = FastAPI()

ALLOWED_GROUP = "dept-engineering"  # must match your Cognito group name

@app.middleware("http")
async def check_department_group(request: Request, call_next):
    encoded_payload = request.headers.get("x-amzn-oidc-data")

    if not encoded_payload:
        raise HTTPException(status_code=401, detail="Not authenticated")

    # Decode JWT payload
    parts = encoded_payload.split(".")
    payload = json.loads(
        base64.b64decode(parts[1] + "==").decode("utf-8")
    )

    # Check department group
    user_groups = payload.get("cognito:groups", [])
    if ALLOWED_GROUP not in user_groups:
        raise HTTPException(
            status_code=403,
            detail="Access denied: not in the authorized department"
        )

    return await call_next(request)

Rebuild and push your image after adding this, then:

kubectl rollout restart deployment fastapi-app

Run in CloudShell
All Placeholders to Replace
Placeholder	Where to find it
<account-id>	Top right of AWS Console
<user-pool-id>	Cognito → User pool → Overview tab
<app-client-id>	Cognito → User pool → App clients tab
<fastapi-alb-sg-id>	EC2 → Security Groups → fastapi-alb-sg
<your-home-ip>	whatismyip.com
<alb-dns-name>	kubectl get ingress fastapi-ingress output
Your 3 Security Layers (No VPN needed)
Anyone on the internet
        ↓
ALB Security Group — blocks all IPs except yours  ← simulates company network
        ↓
Cognito Login — blocks unauthenticated users
        ↓
FastAPI middleware — blocks users not in dept-engineering group
        ↓
App ✓

The Ops/HR tests are acceptance criteria for work still required, not claims
that the current API already enforces them. EKS nodes, NAT Gateways, and
related AWS resources incur ongoing costs; review billing and remove only
resources that are no longer needed.

</details>

##### Learning lab cleanup and cost control #####

AWS prices vary by Region, configuration, and usage. Do not rely on fixed
monthly estimates in this runbook; check the AWS Pricing Calculator and Billing
console for your account and current Region. EKS control plane, EC2 nodes, NAT
Gateway, ALB, data transfer, and storage can incur charges while resources are
idle. Your credits can be consumed even when you are not testing.

When pausing the lab, first remove the Kubernetes Ingress so the controller
can delete the ALB. Then remove the workloads. If you are finished with the
lab, delete the node group and EKS cluster, then remove the NAT Gateway,
released Elastic IPs, and any paid VPC endpoints you created. Delete the VPC
only after its dependent resources are removed. Check **Billing** for any
remaining resources. Keep the existing ECR image if you plan to continue;
the setup does not require pushing another image.


###### Architecure ######

Request Flow (end-to-end)
Step 1
Browser (YOUR_IP) → HTTPS → ALB (internet-facing, public subnet)
Step 2
ALB SG checks source IP → blocks all except YOUR_IP/32
Step 3
ALB authenticate-cognito action → redirects to Cognito hosted UI if no session cookie
Step 4
User signs in at Cognito → ALB receives authorization code → exchanges for tokens via NAT → sets session cookie
Step 5
ALB forwards request to target group → pod IP (target-type: ip)
Step 6
ALB injects x-amzn-oidc-data header (signed JWT with cognito:groups claim)
Step 7
FastAPI auth middleware reads groups claim → allows Ops, returns 403 for HR on /predict and /forecast
Step 8
FastAPI calls SageMaker MLflow (current) or SageMaker Endpoint (future Ops) via IRSA credentials
Step 9
Response: { predicted_cost, model_version, features } → GUI → Browser
