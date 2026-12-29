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

resource "aws_instance" "web" {
  ami           = data.aws_ami.app_ami.id
  instance_type = "t3.small"

  user_data_replace_on_change = true
  user_data = <<-EOF
    #!/bin/bash
    set -euo pipefail

    dnf install -y java-17-amazon-corretto-headless

    useradd --system --home-dir /opt/tomcat --shell /sbin/nologin tomcat
    mkdir -p /opt/tomcat
    curl -fsSL "https://archive.apache.org/dist/tomcat/tomcat-10/v${var.tomcat_version}/bin/apache-tomcat-${var.tomcat_version}.tar.gz" \
      | tar -xz -C /opt/tomcat --strip-components=1
    chown
