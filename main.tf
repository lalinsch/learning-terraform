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

data "aws_vpc" "default" {
  default = true
}

resource "aws_instance" "blog" {
  ami           = data.aws_ami.app_ami.id
  instance_type = var.instance_type

  vpc_security_group_ids = [module.blog_sg.security_group_id]

  user_data_replace_on_change = true
  user_data = <<-EOF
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

  tags = {
    Name = "HelloWorld"
  }
}
resource "aws_security_group" "blog" {
  name        = "blog"
  description = "Allow HTTP and SSH traffic"
  vpc_id      = data.aws_vpc.default.id
}

module "blog_sg" {
  source  = "terraform-aws-modules/security-group/aws"
  version = "~> 5.0"
  name = "blog_new"

  vpc_id  = data.aws_vpc.default.id

  ingress_rules = ["http-80-tcp", "https-443-tcp"]
  ingress_cidr_blocks = ["0.0.0.0/0"]

  egress_rules = ["all-all"]
  egress_cidr_blocks = ["0.0.0.0/0"]

}

resource "aws_security_group_rule" "blog_http_in" {
  type              = "ingress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.blog.id
  }

resource "aws_security_group_rule" "blog_https_in" {
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.blog.id
  }
  
  resource "aws_security_group_rule" "blog_everything_out" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.blog.id
  }