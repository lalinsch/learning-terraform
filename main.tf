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

resource "aws_instance" "blog" {
  ami           = data.aws_ami.app_ami.id
  instance_type = var.instance_type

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

    cat > /etc/systemd/system/tomcat.service <<'UNIT'
    [Unit]
    Description=Apache Tomcat
    After=network.target

    [Service]
    Type=forking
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
