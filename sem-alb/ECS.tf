#----------------------ECS Cluster and capacity provider association-----------------

resource "aws_ecs_cluster" "bia_ecs_cluster" {
  name = "cluster-bia-SEM-ALB"

}


resource "aws_ecs_cluster_capacity_providers" "bia_cluster_cp" {
  cluster_name = aws_ecs_cluster.bia_ecs_cluster.name

  capacity_providers = [aws_ecs_capacity_provider.bia_capacity_provider.name]

  default_capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.bia_capacity_provider.name
    weight            = 100
    base              = 1
  }
}


# Sem ALB: cada task usa a porta 80 fixa da EC2, então roda no máximo 1 task por instância.
# Com 1 instância e 0%/100%, o deploy para a task antiga e depois sobe a nova (queda curta).
resource "aws_ecs_service" "bia_ecs_service" {
  name                               = "service-bia"
  cluster                            = aws_ecs_cluster.bia_ecs_cluster.id
  task_definition                    = aws_ecs_task_definition.bia_task_definition.arn
  desired_count                      = 1
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100
  availability_zone_rebalancing      = "DISABLED"

  # Policies da execution role precisam existir ate o service ser removido.
  depends_on = [
    aws_iam_role_policy_attachment.ecs_task_execution_policy,
    aws_iam_role_policy_attachment.attach_get_secret_value_policy,
  ]

  lifecycle {
    ignore_changes = [desired_count]
  }

  capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.bia_capacity_provider.name
    weight            = 100
    base              = 1
  }

  ordered_placement_strategy {
    type  = "spread"
    field = "attribute:ecs.availability-zone"
  }

}

#-----------------------ECS Task Definition-----------------------------------


resource "aws_ecs_task_definition" "bia_task_definition" {
  family             = "task-def-bia"
  network_mode       = "bridge"
  execution_role_arn = aws_iam_role.bia_ecs_task_execution_role.arn
  task_role_arn      = aws_iam_role.bia_ecs_task_execution_role.arn

  runtime_platform {
    cpu_architecture        = "X86_64"
    operating_system_family = "LINUX"
  }


  container_definitions = jsonencode([
    {
      name              = "bia"
      image             = "${aws_ecr_repository.bia_ecr_repo.repository_url}:latest"
      essential         = true
      cpu               = 1024
      memoryReservation = 400
      environment = [
        {
          name  = "DB_HOST"
          value = "${data.aws_db_instance.bia.address}"
        },
        {
          name  = "DB_PORT"
          value = "5432"
        },
        {
          name  = "DB_SECRET_NAME"
          value = "${data.aws_secretsmanager_secret.bia_db_credentials.name}"
        },
        {
          name  = "DB_REGION"
          value = "us-east-1"
        },
        {
          name  = "DEBUG_SECRET"
          value = "true"
        }
      ]

      # Sem ALB a porta do host é fixa (80) para acessar direto pelo IP público da EC2
      portMappings = [
        {
          containerPort = 8080
          hostPort      = 80
        }
      ]
      logConfiguration = {
        logDriver = "awslogs",
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.bia_log_group.name,
          "awslogs-region"        = "us-east-1"
          "awslogs-stream-prefix" = "bia"
        }

      },
  }])

}




#------------capacity provider, launch template and autoscaling group for ECS cluster-----------------

resource "aws_ecs_capacity_provider" "bia_capacity_provider" {
  name = "bia-capacity-provider-sem-alb"

  auto_scaling_group_provider {
    auto_scaling_group_arn = aws_autoscaling_group.bia_asg.arn

    managed_scaling {
      status                    = "ENABLED"
      target_capacity           = 100
      minimum_scaling_step_size = 1
      maximum_scaling_step_size = 1
    }
  }

  tags = merge(var.default
    , {
      Name = "BIA-Capacity-Provider"
    }
  )

}



resource "aws_autoscaling_group" "bia_asg" {
  name                = "bia-asg-sem-alb"
  max_size            = 1
  min_size            = 1
  desired_capacity    = 1
  vpc_zone_identifier = [local.sub_net-1, local.sub_net-2]


  lifecycle {
    ignore_changes = [desired_capacity]
  }

  launch_template {
    id      = aws_launch_template.bia_lt.id
    version = "$Latest"
  }


  tag {
    key                 = "Name"
    value               = "cluster-bia"
    propagate_at_launch = true
  }


  tag {
    key                 = "AmazonECSManaged"
    value               = ""
    propagate_at_launch = true
  }
}

data "aws_ssm_parameter" "ecs_ami_recommended" {
  name = "/aws/service/ecs/optimized-ami/amazon-linux-2/recommended/image_id"
}

resource "aws_launch_template" "bia_lt" {
  name_prefix   = "bia-lt-sem-alb-"
  image_id      = data.aws_ssm_parameter.ecs_ami_recommended.value
  instance_type = "t3.micro"
  iam_instance_profile { arn = aws_iam_instance_profile.bia_dev.arn }

  # Garante que as policies da role das instancias so sejam removidas DEPOIS
  # do ASG/instancias no destroy. Sem isso o agent ECS perde permissao,
  # fica "Agent disconnected" e o service trava em DRAINING.
  depends_on = [
    aws_iam_role_policy_attachment.ecs_ec2_role,
    aws_iam_role_policy_attachment.ssm,
    aws_iam_role_policy_attachment.ecr_read_only,
  ]
  monitoring { enabled = true }
  user_data = base64encode(<<-EOF
    #!/bin/bash
    echo ECS_CLUSTER=${aws_ecs_cluster.bia_ecs_cluster.name} >> /etc/ecs/ecs.config;
    EOF
  )
  network_interfaces {
    security_groups             = [data.aws_security_group.bia_web.id]
    associate_public_ip_address = true
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size = 35
      volume_type = "gp3"
    }
  }

  tags = merge(var.default
    , {
      Name = "BIA-Launch-Template-sem-alb"
    }
  )
}
