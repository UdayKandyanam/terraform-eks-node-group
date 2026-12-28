locals {
  node_role_name = "${var.cluster_name}-${var.node_group_name}-nodes"

  create_launch_template = var.launch_template != null && var.launch_template.create != null
  use_launch_template    = var.launch_template != null && (var.launch_template.use_id != null || var.launch_template.use_name != null)
  attach_launch_template = local.create_launch_template || local.use_launch_template

  # A created template is always attached at $Latest. An existing template
  # is attached at the version the caller asked for, $Default when unset.
  launch_template_id      = local.create_launch_template ? aws_launch_template.this[0].id : try(var.launch_template.use_id, null)
  launch_template_name    = local.use_launch_template ? var.launch_template.use_name : null
  launch_template_version = local.create_launch_template ? "$Latest" : try(var.launch_template.use_version, "$Default")
}

resource "aws_launch_template" "this" {
  count = local.create_launch_template ? 1 : 0

  name_prefix = "${var.cluster_name}-${var.node_group_name}-"
  image_id    = var.launch_template.create.image_id
  user_data   = var.launch_template.create.user_data != null ? base64encode(var.launch_template.create.user_data) : null

  ebs_optimized = var.launch_template.create.ebs_optimized

  dynamic "block_device_mappings" {
    for_each = var.launch_template.create.block_device_mappings
    content {
      device_name = block_device_mappings.value.device_name
      ebs {
        volume_size           = block_device_mappings.value.volume_size
        volume_type           = block_device_mappings.value.volume_type
        encrypted             = block_device_mappings.value.encrypted
        delete_on_termination = block_device_mappings.value.delete_on_termination
      }
    }
  }

  metadata_options {
    http_endpoint               = var.launch_template.create.metadata_options.http_endpoint
    http_tokens                 = var.launch_template.create.metadata_options.http_tokens
    http_put_response_hop_limit = var.launch_template.create.metadata_options.http_put_response_hop_limit
  }

  monitoring {
    enabled = var.launch_template.create.monitoring_enabled
  }

  tag_specifications {
    resource_type = "instance"
    tags          = var.tags
  }

  tags = var.tags
}

resource "aws_iam_role" "nodes" {
  name = local.node_role_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowEC2AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "worker_node" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "cni" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

resource "aws_iam_role_policy_attachment" "ecr_read_only" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_eks_node_group" "this" {
  cluster_name    = var.cluster_name
  node_group_name = var.node_group_name
  node_role_arn   = aws_iam_role.nodes.arn
  subnet_ids      = var.subnet_ids
  instance_types  = var.instance_types

  # The node group ignores disk_size once a launch template is attached, so
  # the module leaves it unset in that case instead of sending a value AWS
  # would silently drop. Volume size then comes from the template's block
  # device mappings.
  disk_size = local.attach_launch_template ? null : var.disk_size

  scaling_config {
    desired_size = var.desired_capacity
    min_size     = var.min_capacity
    max_size     = var.max_capacity
  }

  update_config {
    max_unavailable = 1
  }

  dynamic "launch_template" {
    for_each = local.attach_launch_template ? [1] : []
    content {
      id      = local.launch_template_id
      name    = local.launch_template_name
      version = local.launch_template_version
    }
  }

  labels = var.labels

  dynamic "taint" {
    for_each = var.taints
    content {
      key    = taint.value.key
      value  = taint.value.value
      effect = taint.value.effect
    }
  }

  tags = var.tags

  # The scaling relationship spans three variables, so it lives here as a
  # precondition instead of a variable validation block. That keeps the
  # guardrail working on every Terraform version the module supports.
  lifecycle {
    precondition {
      condition     = var.min_capacity <= var.desired_capacity && var.desired_capacity <= var.max_capacity
      error_message = "Scaling sizes must satisfy min_capacity <= desired_capacity <= max_capacity."
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.worker_node,
    aws_iam_role_policy_attachment.cni,
    aws_iam_role_policy_attachment.ecr_read_only,
  ]
}
