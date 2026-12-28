# Terraform EKS Node Group

A reusable Terraform module that creates an Amazon EKS managed node group, plus the IAM role the nodes need to join the cluster and pull images. I wrote it the way I want node groups defined on a platform team: one small module, typed inputs with guardrails, and tests that run without AWS credentials.

The module creates:

- An `aws_eks_node_group` with parameterized scaling, instance types, disk size, labels, and taints
- An `aws_iam_role` for the nodes with the three standard managed policies attached: `AmazonEKSWorkerNodePolicy`, `AmazonEKS_CNI_Policy`, and `AmazonEC2ContainerRegistryReadOnly`
- Optionally, an `aws_launch_template` the module creates from a custom AMI, bootstrap user data, extra volumes, and metadata options, or an existing launch template attached by ID or name

The EKS cluster itself is created outside this module. The module joins a node group to a cluster that already exists.

## Usage

```hcl
module "eks_node_group" {
  source = "github.com/UdayKandyanam/terraform-eks-node-group"

  cluster_name    = "example-platform"
  node_group_name = "general-workers"
  subnet_ids = [
    "subnet-0123456789abcdef0",
    "subnet-0123456789abcdef1",
    "subnet-0123456789abcdef2",
  ]

  instance_types   = ["t3.large", "t3.xlarge"]
  desired_capacity = 3
  min_capacity     = 2
  max_capacity     = 6
  disk_size        = 50

  labels = {
    workload = "general"
    team     = "platform"
  }

  tags = {
    Environment = "example"
    ManagedBy   = "terraform"
  }
}
```

A complete root module that calls this module lives in `examples/complete`. It targets region us-east-1 and uses placeholder subnet IDs from a fictional VPC, so swap in real subnet IDs from your own VPC before applying it. It also shows a second pool on a custom AMI.

## Custom AMI with a launch template

Pass `launch_template` to run nodes from your own image instead of the managed default. Set `create` and the module builds the template, or set `use_id` or `use_name` to attach one that already exists.

```hcl
module "eks_node_group_custom_ami" {
  source = "github.com/UdayKandyanam/terraform-eks-node-group"

  cluster_name    = "example-platform"
  node_group_name = "custom-ami-workers"
  subnet_ids = [
    "subnet-0123456789abcdef0",
    "subnet-0123456789abcdef1",
  ]

  launch_template = {
    create = {
      image_id = "ami-0123456789abcdef0"
      user_data = <<-EOT
        #!/bin/bash
        /etc/eks/bootstrap.sh example-platform
      EOT
      block_device_mappings = [
        {
          device_name = "/dev/xvda"
          volume_size = 80
        }
      ]
    }
  }
}
```

A created template is attached at `$Latest`. An existing template attaches at the version you name, `$Default` when you leave `use_version` unset. The module base64 encodes `user_data` for you, defaults IMDSv2 to tokens required, and encrypts the volumes it creates. When a launch template is attached, `disk_size` is left unset, since AWS ignores it then, and the root volume size comes from the template's block device mappings instead. The `launch_template_id` output carries the created template's ID, or the ID you attached; it is null when the template is attached by name.

## Inputs

| Name | Type | Default | Required | Description |
| ---- | ---- | ------- | -------- | ----------- |
| cluster_name | string | n/a | yes | Name of the existing EKS cluster the node group joins. |
| node_group_name | string | n/a | yes | Name of the managed node group. |
| subnet_ids | list(string) | n/a | yes | Subnet IDs the nodes run in. Use private subnets for production clusters. |
| instance_types | list(string) | ["t3.large"] | no | Instance types for the nodes. Listing more than one type helps when a single type is short on capacity. |
| desired_capacity | number | 2 | no | Desired number of nodes. The cluster autoscaler or Karpenter may move the real count after creation. |
| min_capacity | number | 1 | no | Minimum number of nodes the group scales down to. |
| max_capacity | number | 3 | no | Maximum number of nodes the group scales up to. |
| disk_size | number | 50 | no | Root volume size in GiB for each node. |
| labels | map(string) | {} | no | Kubernetes labels applied to the nodes in this group. |
| taints | list(object) | [] | no | Kubernetes taints applied to the nodes in this group. |
| tags | map(string) | {} | no | Tags applied to the node group and the IAM role. |
| launch_template | object | null | no | Launch template for the node group. `create` builds one from a custom AMI, `use_id` or `use_name` attaches an existing one. See the custom AMI section above. |

## Outputs

| Name | Description |
| ---- | ----------- |
| node_group_id | ID of the managed node group. |
| node_group_status | Current status of the managed node group. |
| node_role_arn | ARN of the IAM role the nodes run as. |
| autoscaling_group_name | Name of the autoscaling group backing the node group. Null until the group reports its resources after creation. |
| launch_template_id | ID of the launch template attached to the node group. Null when no launch template is used, or when the template is attached by name. |

## Design choices

**Managed node group over self-managed nodes.** AWS handles node replacement and AMI updates for managed groups, and the update config in this module caps unavailable nodes at one during an update. A self-managed group gives more control over the image and bootstrap script, and costs the team the operational work that comes with it. For general worker capacity, managed is the right default.

**IAM lives in the module.** A node group that cannot join the cluster or pull images fails in ways that look like cluster problems. Keeping the role and its three policy attachments next to the node group means the pair is always created together, in the right order, and torn down together.

**Validation as guardrails.** Inputs fail early when a wrong value is a real failure: empty subnet and instance type lists, disk sizes outside 20 to 100 GiB, and negative capacities are all rejected by variable validation. The scaling relationship, min no greater than desired and desired no greater than max, spans three variables, so it is enforced by a lifecycle precondition on the node group resource. That keeps the check working on every Terraform version the module supports.

**Labels and taints are inputs, not afterthoughts.** Scheduling behavior is part of what a node group is. Passing labels and taints through dynamic blocks keeps one module useful for general pools and for dedicated pools that only some workloads may land on. Each taint entry sets a key, an optional value, and an effect such as NO_SCHEDULE.

**Launch template as one input, two modes.** Creating a template and attaching an existing one are the same decision from the caller's side, so they share one `launch_template` variable with validation that rejects mixing them. The created template stays minimal on purpose: AMI, bootstrap user data, block device mappings, IMDSv2, and monitoring, with the module's tags on the instances it launches. A created template attaches at `$Latest` so a new template version rolls out with the next node replacement; an existing template attaches at the version you pin, so a shared template does not move under you.

## Running the tests

The tests use the Terraform test framework with a mock AWS provider, so they need no AWS credentials and never touch a real account.

```bash
terraform init
terraform fmt -check -recursive
terraform validate
terraform test
```

The test files cover nine runs: scaling values pass from variables to the node group unchanged, labels land on the node group, a scaling setup with min greater than max is rejected, no template is created or attached by default, a template is created from a custom AMI with the user data base64 encoded and the volume and metadata settings carried through, an existing template attaches by ID at the requested version, an existing template attaches by name at `$Default`, and the two validation rules reject an ID together with a name and a created template together with an existing ID.

The `disk_size` behavior is not asserted in the test files: the AWS provider marks `disk_size` computed, so its planned value reads "known after apply" once the module leaves it unset, and a plan-time assertion cannot read it. The verbose plan output shows it directly: without a template the plan shows `disk_size = 50`, and in each of the three template runs it shows `disk_size = (known after apply)`, meaning the module sent no value.

## Limits

- No IRSA or EKS add-on management. Cluster add-ons such as the VPC CNI and kube-proxy, and IAM roles for service accounts, belong in a companion module rather than in this one.
- One node group per call. Call the module once per pool.

## Roadmap

1. An EKS add-ons companion module covering the standard add-ons and IRSA roles.
2. A multi node group example showing general and dedicated pools side by side.

## License

MIT, see LICENSE.
