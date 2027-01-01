data "aws_ami" "app_ami" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

variable "tomcat_version" {
  type    = string
  default = "10.1.33"
}

resource "aws_security_group" "blog" {
  name        = "blog"
  description = "Allow HTTP and SSH traffic"
  vpc_id      = module.blog_vpc.vpc_id
}

module "blog_sg" {
  source  = "terraform-aws-modules/security-group/aws"
  version = "~> 5.0"
  name    = "blog"

  vpc_id = module.blog_vpc.vpc_id

  ingress_rules       = ["http-80-tcp", "https-443-tcp"]
  ingress_cidr_blocks = ["0.0.0.0/0"]

  egress_rules       = ["all-all"]
  egress_cidr_blocks = ["0.0.0.0/0"]

}


module "blog_vpc" {
  source = "terraform-aws-modules/vpc/aws"

  name = "dev"
  cidr = "10.0.0.0/16"

  azs             = ["us-west-2a", "us-west-2b", "us-west-2c"]
  private_subnets = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  public_subnets  = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]

  enable_nat_gateway = true

  tags = {
    Terraform   = "true"
    Environment = "dev"
  }
}

module "blog_alb" {
  source = "terraform-aws-modules/alb/aws"

  name    = "blog-alb"
  vpc_id  = module.blog_vpc.vpc_id
  subnets = module.blog_vpc.public_subnets
  enable_deletion_protection = false

  security_groups = [module.blog_sg.security_group_id]

  listeners = {
    blog-http = {
      port     = 80
      protocol = "HTTP"
      forward = {
        target_group_arn = aws_lb_target_group.blog.arn
      }
    }
  }

  tags = {
    Environment = "dev"
  }
}

resource "aws_lb_target_group" "blog" {
  name     = "blog"
  port     = 80
  protocol = "HTTP"
  vpc_id   = module.blog_vpc.vpc_id
}

module "blog_autoscaling" {
  source  = "terraform-aws-modules/autoscaling/aws"
  version = "9.3.2"

  name = "blog"

  min_size = 1
  max_size = 2

  vpc_zone_identifier = module.blog_vpc.private_subnets

  launch_template_name = "blog"
  security_groups      = [module.blog_sg.security_group_id]

  instance_type = var.instance_type
  image_id      = data.aws_ami.app_ami.id

  user_data = base64encode(<<-EOF
    #!/bin/bash
    set -euo pipefail

    dnf install -y java-17-amazon-corretto-headless

    useradd --system --home-dir /opt/tomcat --shell /sbin/nologin tomcat
    mkdir -p /opt/tomcat
    curl -fsSL "https://archive.apache.org/dist/tomcat/tomcat-10/v${var.tomcat_version}/bin/apache-tomcat-${var.tomcat_version}.tar.gz" \
      | tar -xz -C /opt/tomcat --strip-components=1
    chown -R tomcat:tomcat /opt/tomcat
    sed -i 's/port="8080"/port="80"/' /opt/tomcat/conf/server.xml

    cat > /etc/systemd/system/tomcat.service <<'UNIT'
    [Unit]
    Description=Apache Tomcat
    After=network.target

    [Service]
    Type=forking
    AmbientCapabilities=CAP_NET_BIND_SERVICE
    User=tomcat
    Group=tomcat
    Environment=JAVA_HOME=/usr/lib/jvm/jre-17
    Environment=CATALINA_HOME=/opt/tomcat
    ExecStart=/opt/tomcat/bin/startup.sh
    ExecStop=/opt/tomcat/bin/shutdown.sh

    [Install]
    WantedBy=multi-user.target
    UNIT

    systemctl daemon-reload
    systemctl enable --now tomcat
  EOF
  )

  traffic_source_attachments = {
    blog-alb = {
      traffic_source_identifier = aws_lb_target_group.blog.arn
    }
  }
}