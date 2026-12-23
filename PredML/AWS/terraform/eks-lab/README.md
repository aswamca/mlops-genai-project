# PredML EKS learning stack

This Terraform root and its modules create a disposable, public-IP-restricted
learning environment. It uses a separate remote state key from the existing
SageMaker/S3/API-ECR stack:

```text
PredML/AWS/terraform/eks-lab/
PredML/AWS/terraform/modules/learning-eks/
PredML/AWS/k8s/
PredML/AWS/docker/
PredML/AWS/ui/
cicd/Jenkinsfile-eks
```

The stack provisions a new VPC, Internet Gateway, two public and two private
subnets, one zonal NAT Gateway, route tables, EKS and a one-node `t3.small`
managed node group, IAM roles and IRSA, ACM DNS validation, a Cognito user
pool/domain, a UI ECR repository, and the Route 53 alias. The app/API are
deployed as `ClusterIP` Services; the Ingress creates an internet-facing ALB
whose listener accepts only the configured public IPv4 `/32`.

The Terraform root reads outputs from the original `predml/terraform.tfstate`
for the existing S3 bucket and API ECR repository. It does not manage or
destroy those shared resources. Its own state is stored at
`predml/learning-eks/terraform.tfstate`.

## Before running Jenkins

1. If the console-created learning VPC, NAT Gateway, EKS cluster, and node
   group are still running, delete them first to avoid duplicate charges.
   Keep the existing shared SageMaker, S3, and ECR resources. The Terraform
   cluster uses the name `predml-learning-eks`.
2. Ensure the original Terraform stack has been applied and its state bucket
   contains outputs for the S3 bucket and API ECR repository. The model
   package group `predml-cost-forecaster` must contain at least one
   **Approved** version in SageMaker Model Registry before the API can become
   ready. Stage 11 registers packages as `PendingManualApproval`; approve the
   intended package in the SageMaker Console first.
3. Use a public Route 53 hosted zone for a domain you control. The hostname
   must be covered by that zone. ACM DNS validation records and the final ALB
   alias are managed by this stack.
4. Configure Jenkins credentials `AWS_ACCESS_KEY_ID`,
   `AWS_SECRET_ACCESS_KEY`, and `AWS_ACCOUNT_ID`. The Windows agent needs
   Terraform, AWS CLI, kubectl, and Docker Desktop. Jenkins downloads a pinned
   Helm binary and checks its SHA-256.
5. In **Build with Parameters**, select `deploy` and provide:
   - `PUBLIC_ACCESS_CIDR`: the public IPv4 address used by the Jenkins Windows
     agent and the browser you'll use to open the app, followed by `/32`.
     Find it from that same network with
     `(Invoke-RestMethod -Uri 'https://checkip.amazonaws.com').Trim()` in
     PowerShell, or search the web for "what is my IP". For example, if it
     returns `203.0.113.10`, enter `203.0.113.10/32`. The Jenkins pipeline
     removes whitespace from this value before validation, so spaces before,
     after, or between address/CIDR characters are accepted. This address restricts
     both the ALB and the EKS public API. If Jenkins and your browser use
     different public IPs, the current pipeline configuration will not work
     for both; run them from the same network or update the allow-list design.
   - `APP_HOSTNAME`: a hostname under a domain you own that has a **public**
     Route 53 hosted zone. For example, if the zone is `example.com`, enter
     `predml.example.com`. Do not include `https://` or a path.
   - `ROUTE53_ZONE_ID`: the ID of that existing public hosted zone. In the AWS
     Console, open **Route 53 > Hosted zones**, select the zone for your
     domain, and copy its **Hosted zone ID** (it starts with `Z`). Or, with
     AWS CLI access to the account, replace `example.com.` and run:

     ```powershell
     aws route53 list-hosted-zones --query "HostedZones[?Name=='example.com.'].[Id,Name,Config.PrivateZone]" --output table
     ```

     Choose the matching zone where `PrivateZone` is `False`. If the CLI shows
     an ID like `/hostedzone/Z1234567890ABC`, enter only `Z1234567890ABC`.
   - `COGNITO_DOMAIN_PREFIX`: a globally unique, lowercase Cognito domain
     prefix. AWS will reject a prefix already used in this region.
6. The pipeline creates the infrastructure, builds/pushes a compatible API image under a
   new immutable tag in the existing `predml-api` ECR repository, builds/pushes
   the static GUI image to its new ECR repository, installs the AWS Load
   Balancer Controller, deploys Kubernetes manifests, waits for the ALB, and
   publishes the Route 53 alias.
7. Create an approved test user in the Cognito user pool from the AWS Console.
   Self-service sign-up is disabled. Then open the `https://` URL printed at
   the end of the pipeline and sign in.

The existing local `predml-api` image is **not** deployed unchanged: its
filesystem-backed configuration is not suitable for EKS and it lacks the
SageMaker MLflow plugin dependency. The EKS pipeline builds an AWS-specific
image from `PredML/AWS/src/requirements-aws.txt` and the AWS stage code. The
static GUI is built from `PredML/AWS/ui/` and proxies `/api/*` to the in-cluster
API service.

The Cognito/ALB flow authenticates users but does not implement application
role authorization. Do not treat it as Ops-versus-HR authorization.
The API loads the newest approved model package and its S3 artifact directly
from SageMaker Model Registry; inference runs inside the EKS API pod and does
not require a running MLflow tracking server or SageMaker endpoint. The
training and model-registration pipeline still uses MLflow to select and
publish champions. Prediction also requires online feature JSON in the
existing S3 bucket; API readiness fails if no approved package or required
feature data is available.

The default worker is `t3.small` (2 GiB RAM) to reduce EC2 cost. Kubernetes
system pods and the API share that memory, so the API may be evicted or fail
to start under memory pressure; use `t3.medium` if that occurs.

The Jenkins installer passes the AWS Region and VPC ID explicitly to the AWS
Load Balancer Controller. This avoids relying on EC2 instance metadata from
the controller pod, which may be unavailable in the cluster network.

## Selective cleanup, destroy, and costs

To pause the EKS control plane, worker, and NAT Gateway while keeping the rest
of the Terraform stack, select `destroy-eks-nat-plan` first. Review the saved
plan. When ready to remove them, run `destroy-eks-nat`; Jenkins verifies the
plan contains only EKS cluster/node-group/OIDC-provider and IRSA deletions,
and NAT Gateway/EIP deletions. It then removes the Ingress, waits for the
AWS ALB to be deleted, removes the controller, and applies the plan. If the
ALB remains after 15 minutes, Jenkins stops before applying the Terraform
plan. The VPC, subnets, internet gateway, cluster/node IAM roles, Cognito,
ACM, Route 53, and ECR resources remain. Private subnets lose outbound
internet access; the private route may remain in a blackhole state pointing to
the deleted NAT Gateway until a later `deploy` recreates the gateway and
updates the route. Remaining resources may still incur charges. The Route 53
app alias may still point to the removed load balancer until the next
deployment updates it.

Select `destroy` and re-enter the same public CIDR, hostname, hosted-zone ID,
and Cognito domain prefix. Jenkins deletes the Ingress first and waits for its
ALB cleanup, uninstalls the controller, then destroys only resources in this
EKS Terraform state. The original shared SageMaker/S3/ECR stack is not
destroyed. Verify the AWS Billing console and remaining resources afterward.

The EKS control plane, EC2 node, NAT Gateway, ALB, public IPv4/EIP, and other
resources incur charges while running; a one-node count does not stop these
charges. Use `destroy` when finished rather than leaving the stack idle.
