mock_provider "aws" {}

variables {
  cluster_name     = "example-platform"
  node_group_name  = "general-workers"
  subnet_ids       = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
  instance_types   = ["t3.large"]
  desired_capacity = 3
  min_capacity     = 2
  max_capacity     = 6
  disk_size        = 50
}

run "no_launch_template_by_default" {
  command = plan

  assert {
    condition     = length(aws_launch_template.this) == 0
    error_message = "No launch template should be created when launch_template is null."
  }

  assert {
    condition     = length(aws_eks_node_group.this.launch_template) == 0
    error_message = "The node group should carry no launch_template block when launch_template is null."
  }

  assert {
    condition     = aws_eks_node_group.this.disk_size == var.disk_size
    error_message = "Without a launch template, disk_size should come from the variable."
  }
}

run "create_launch_template_from_ami" {
  command = plan

  variables {
    launch_template = {
      create = {
        image_id  = "ami-0123456789abcdef0"
        user_data = "#!/bin/bash\necho hello"
        block_device_mappings = [
          {
            device_name = "/dev/xvda"
            volume_size = 80
          }
        ]
        metadata_options = {
          http_tokens = "required"
        }
      }
    }
  }

  assert {
    condition     = length(aws_launch_template.this) == 1
    error_message = "Setting launch_template.create should create one launch template."
  }

  assert {
    condition     = aws_launch_template.this[0].image_id == "ami-0123456789abcdef0"
    error_message = "The custom AMI did not reach the launch template."
  }

  assert {
    condition     = aws_launch_template.this[0].user_data == base64encode("#!/bin/bash\necho hello")
    error_message = "User data should be stored base64 encoded on the launch template."
  }

  assert {
    condition     = aws_launch_template.this[0].block_device_mappings[0].ebs[0].volume_size == 80
    error_message = "The root volume size did not reach the launch template block device mapping."
  }

  assert {
    condition     = aws_launch_template.this[0].metadata_options[0].http_tokens == "required"
    error_message = "The metadata http_tokens setting did not reach the launch template."
  }

  assert {
    condition     = aws_launch_template.this[0].metadata_options[0].http_endpoint == "enabled"
    error_message = "metadata_options.http_endpoint should default to enabled."
  }

  assert {
    condition     = length(aws_eks_node_group.this.launch_template) == 1
    error_message = "The created launch template should be attached to the node group."
  }

  assert {
    condition     = aws_eks_node_group.this.launch_template[0].version == "$Latest"
    error_message = "A created launch template should be attached at $Latest."
  }
}

run "use_existing_launch_template_by_id" {
  command = plan

  variables {
    launch_template = {
      use_id      = "lt-0123456789abcdef0"
      use_version = "3"
    }
  }

  assert {
    condition     = length(aws_launch_template.this) == 0
    error_message = "Attaching an existing template should not create one."
  }

  assert {
    condition     = aws_eks_node_group.this.launch_template[0].id == "lt-0123456789abcdef0"
    error_message = "The existing template ID did not reach the node group."
  }

  assert {
    condition     = aws_eks_node_group.this.launch_template[0].version == "3"
    error_message = "The requested template version did not reach the node group."
  }
}

run "use_existing_launch_template_by_name_defaults_version" {
  command = plan

  variables {
    launch_template = {
      use_name = "platform-nodes"
    }
  }

  assert {
    condition     = aws_eks_node_group.this.launch_template[0].name == "platform-nodes"
    error_message = "The existing template name did not reach the node group."
  }

  assert {
    condition     = aws_eks_node_group.this.launch_template[0].version == "$Default"
    error_message = "An existing template with no version should attach at $Default."
  }
}

run "validation_rejects_id_and_name_together" {
  command = plan

  variables {
    launch_template = {
      use_id   = "lt-0123456789abcdef0"
      use_name = "platform-nodes"
    }
  }

  expect_failures = [
    var.launch_template,
  ]
}

run "validation_rejects_create_with_use_id" {
  command = plan

  variables {
    launch_template = {
      use_id = "lt-0123456789abcdef0"
      create = {
        image_id = "ami-0123456789abcdef0"
      }
    }
  }

  expect_failures = [
    var.launch_template,
  ]
}
