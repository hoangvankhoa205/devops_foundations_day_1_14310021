# Vervium CloudAI on AWS with OpenTofu + Packer

These are the OpenTofu and Packer versions of the console labs. Everything runs in `ap-southeast-1`; change the `region` variable in both tools if you want another region.

| Folder | Lab | What it deploys |
|---|---|---|
| `tofu/ec2/` | Deploy on a VM | 1 EC2 instance; the app is copied over SSH and started with `nohup` |
| `packer/` + `tofu/asg/` | Deploy on multiple VMs | A custom AMI, run by an Auto Scaling Group behind an Application Load Balancer |

## Prerequisites

- AWS credentials in your terminal. Check with `aws sts get-caller-identity`.
- OpenTofu 1.8 or later (`tofu version`).
- Packer 1.14 or later, for the second lab: `mise use -g packer@1.14.2`.

---

## Lab: Deploy on a VM (`tofu/ec2/`)

What it creates:
- An EC2 key pair from `~/.ssh/id_ed25519.pub`.
- The `http-ssh` security group: port 8080 open to everyone, SSH only from your current IP.
- An Ubuntu 26.04 t3.micro instance. Provisioners copy `app/` onto it and run `deploy.sh`, which installs mise, Node and npm packages and starts the app.

```sh
cd tofu/ec2
tofu init
tofu plan
tofu apply

curl $(tofu output -raw url)       # or open it in a browser (type http:// explicitly)
$(tofu output -raw ssh)            # SSH in to look around
```

Notes:
- Use a different key with `-var ssh_key_path=~/.ssh/other_key`.
- If your public IP changes, run `tofu apply` again to update the SSH rule.
- Provisioners only run when the instance is created. To deploy app changes, run `tofu apply -replace=aws_instance.app`.
- The app is started with `nohup`, so it doesn't come back after a reboot. The next lab fixes that with systemd.

Cleanup:
```sh
tofu plan -destroy
tofu destroy
```

---

## Lab: Deploy on multiple VMs (`packer/` + `tofu/asg/`)

### 1. How the app runs

- `app/app.js` builds the Express app and `app/server.js` runs it in cluster mode, with one worker per CPU core.
- `app/install-dependencies.sh` installs mise, Node (version from `app/.mise.toml`) and the npm packages.
- `app/vervium-cloud-ai.service` is a systemd unit. It runs the app as `app-user`, starts it on boot and restarts it if it crashes.

Try it locally:
```sh
cd app && npm install && npm start    # logs "Starting N workers"
curl localhost:8080
```

### 2. Build the AMI (`packer/`)

The template takes the latest Ubuntu 26.04 AMI and then:
- installs `libatomic1`, which Node 25 needs;
- creates `app-user` and copies `app/` to `/home/app-user/app`;
- runs `install-dependencies.sh` as `app-user`;
- enables the systemd service.

The AMI name looks like `vervium-cloud-ai-YYYYMMDD-hhmmss`, and the AMI is tagged with the git commit, build time and base AMI.

Always run Packer on the directory (`.`), not on a single file:

```sh
cd packer
packer init .
packer fmt -check .
packer validate .
packer build -var git_commit=$(git rev-parse --short HEAD) .
```

The build takes about 5 to 8 minutes. At the end it prints something like:
```
==> amazon-ebs.ubuntu: AMIs were created:
ap-southeast-1: ami-0123456789abcdef0
```
Write the AMI ID down; you'll need it for cleanup.

### 3. Deploy the ASG + ALB (`tofu/asg/`)

What it creates:
- **AMI:** by default the newest `vervium-cloud-ai-*` AMI you own. Pin one with `-var ami_id=ami-xxx`.
- **Security groups:** the internet can reach only the ALB on port 8080, and the instances accept port 8080 only from the ALB. The instances have no SSH and no outbound internet, because everything the app needs is baked into the AMI.
- **Launch template:** t3.micro with IMDSv2 required.
- **ASG:** min 1, desired 2, max 4, spread across the default VPC's 3 availability zones, using ELB health checks.
- **ALB:** internet-facing, with a listener on 8080 that forwards to a target group. The target group health-checks `/` on the traffic port, which replaces the lab's manual "Edit health check" step.

```sh
cd tofu/asg
tofu init
tofu plan
tofu apply

curl $(tofu output -raw url)
```

The targets take about 2 minutes to become healthy, so you may get `502`/`503` until then. To check on them:
```sh
aws elbv2 describe-target-health \
  --target-group-arn $(aws elbv2 describe-target-groups --names vervium-cloud-ai --query 'TargetGroups[0].TargetGroupArn' --output text) \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output table
```

`tofu plan` fails with `Your query returned no results` if you haven't built an AMI yet. Do step 2 first.

### 4. Extra exercises

**Auto healing:** terminate one instance. The ASG notices and launches a replacement within a minute or two.
```sh
ID=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names vervium-cloud-ai \
  --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)
aws ec2 terminate-instances --instance-ids $ID
watch -n 10 "aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names vervium-cloud-ai \
  --query 'AutoScalingGroups[0].Instances[].[InstanceId,LifecycleState,HealthStatus]' --output table"
```

**Rolling out a new version:** change the app (for example a metric in `app/app.js`), then build and apply:
```sh
cd packer && packer build -var git_commit=$(git rev-parse --short HEAD) .
cd ../tofu/asg && tofu apply
```
The apply creates a new launch template version, and the ASG's instance refresh replaces the instances one at a time while keeping at least 50% healthy.

**Scaling:** change `desired_capacity` (within 1 to 4) in `tofu/asg/main.tf` and apply, or add an `aws_autoscaling_policy` for target-tracking scaling on CPU.

**Shell access:** the instances have no SSH. If you need a shell, use SSM Session Manager. That needs an instance profile with `AmazonSSMManagedInstanceCore` and outbound HTTPS, neither of which is set up here.

### 5. Cleanup

```sh
cd tofu/asg
tofu plan -destroy
tofu destroy

# Deregister every AMI you built, and delete its snapshot
aws ec2 describe-images --owners self --filters Name=name,Values='vervium-cloud-ai-*' \
  --query 'Images[].[ImageId,Name]' --output table
aws ec2 deregister-image --image-id <ami-xxx> --delete-associated-snapshots
```
