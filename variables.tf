variable "cluster_name" {
  description = "Name of the existing EKS cluster the node group joins."
  type        = string

  validation {
    condition     = length(var.cluster_name) > 0
    error_message = "cluster_name must not be empty."
  }
}

variable "node_group_name" {
  description = "Name of the managed node group."
  type        = string

  validation {
    condition     = length(var.node_group_name) > 0
    error_message = "node_group_name must not be empty."
  }
}

variable "subnet_ids" {
  description = "Subnet IDs the nodes run in. Use private subnets for production clusters."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) > 0
    error_message = "subnet_ids must contain at least one subnet."
  }
}

variable "instance_types" {
  description = "Instance types for the nodes. Listing more than one type helps when a single type is short on capacity."
  type        = list(string)
  default     = ["t3.large"]

  validation {
    condition     = length(var.instance_types) > 0
    error_message = "instance_types must contain at least one instance type."
  }
}

variable "desired_capacity" {
  description = "Desired number of nodes. The cluster autoscaler or Karpenter may move the real count after creation."
  type        = number
  default     = 2

  validation {
    condition     = var.desired_capacity >= 0
    error_message = "desired_capacity must be zero or more."
  }
}

variable "min_capacity" {
  description = "Minimum number of nodes the group scales down to."
  type        = number
  default     = 1

  validation {
    condition     = var.min_capacity >= 0
    error_message = "min_capacity must be zero or more."
  }
}

variable "max_capacity" {
  description = "Maximum number of nodes the group scales up to."
  type        = number
  default     = 3

  validation {
    condition     = var.max_capacity >= 1
    error_message = "max_capacity must be at least one."
  }
}

variable "disk_size" {
  description = "Root volume size in GiB for each node."
  type        = number
  default     = 50

  validation {
    condition     = var.disk_size >= 20 && var.disk_size <= 100
    error_message = "disk_size must be between 20 and 100 GiB."
  }
}

variable "labels" {
  description = "Kubernetes labels applied to the nodes in this group."
  type        = map(string)
  default     = {}
}

variable "taints" {
  description = "Kubernetes taints applied to the nodes in this group."
  type = list(object({
    key    = string
    value  = optional(string)
    effect = string
  }))
  default = []
}

variable "tags" {
  description = "Tags applied to the node group and the IAM role."
  type        = map(string)
  default     = {}
}

variable "launch_template" {
  description = "Launch template for the node group. Leave null to use the managed defaults. Set use_id or use_name to attach an existing template, or set create to have the module create one with a custom AMI, bootstrap user data, extra volumes, and metadata options."
  type = object({
    use_id      = optional(string)
    use_name    = optional(string)
    use_version = optional(string, "$Default")
    create = optional(object({
      image_id  = string
      user_data = optional(string)
      block_device_mappings = optional(list(object({
        device_name           = string
        volume_size           = optional(number)
        volume_type           = optional(string, "gp3")
        encrypted             = optional(bool, true)
        delete_on_termination = optional(bool, true)
      })), [])
      metadata_options = optional(object({
        http_endpoint               = optional(string, "enabled")
        http_tokens                 = optional(string, "required")
        http_put_response_hop_limit = optional(number, 1)
      }), {})
      monitoring_enabled = optional(bool, false)
      ebs_optimized      = optional(bool, true)
    }))
  })
  default = null

  validation {
    condition     = var.launch_template == null || var.launch_template.create == null || (var.launch_template.use_id == null && var.launch_template.use_name == null)
    error_message = "launch_template.create cannot be set together with use_id or use_name. Pick one: create a template or attach an existing one."
  }

  validation {
    condition     = var.launch_template == null || var.launch_template.use_id == null || var.launch_template.use_name == null
    error_message = "launch_template.use_id and use_name cannot both be set. Attach an existing template by ID or by name, not both."
  }

  validation {
    condition     = var.launch_template == null || var.launch_template.create != null || var.launch_template.use_id != null || var.launch_template.use_name != null
    error_message = "launch_template must name a template to create or one to attach. Set create, use_id, or use_name."
  }
}
