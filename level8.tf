terraform {
  required_providers {
    yandex = { source = "yandex-cloud/yandex" }
  }
}

variable "ssh_public_key" {
  type = string
}

provider "yandex" {
  cloud_id  = "b1gea6lg8epsar5jbb8o"
  folder_id = "b1grv4qv24kt23q5bjdl"
  zone      = "ru-central1-a"
}

locals {
  network_id = "enpkjcp255a4iu3707ej"
  subnet_id  = "e9bsiq4r2tbaemmh9b89"
  zone       = "ru-central1-a"
  backends   = toset(["hw4-web-67a", "hw4-web-67b"])
}

resource "yandex_vpc_subnet" "backend_b" {
  name           = "hw4-backends-b-67"
  zone           = "ru-central1-b"
  network_id     = local.network_id
  v4_cidr_blocks = ["10.67.229.224/28"]
}

resource "yandex_vpc_subnet" "backend_d" {
  name           = "hw4-backends-d-67"
  zone           = "ru-central1-d"
  network_id     = local.network_id
  v4_cidr_blocks = ["10.67.230.224/28"]
}

data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2404-lts"
}

resource "yandex_vpc_security_group" "balancer" {
  name       = "hw4-balancer-67"
  network_id = local.network_id

  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    protocol          = "TCP"
    port              = 30080
    predefined_target = "loadbalancer_healthchecks"
  }
  egress {
    protocol       = "TCP"
    port           = 8080
    v4_cidr_blocks = ["10.67.228.224/28", "10.67.230.224/28"]
  }
}

resource "yandex_vpc_security_group" "backend" {
  name       = "hw4-backends-67"
  network_id = local.network_id

  ingress {
    protocol          = "TCP"
    port              = 8080
    security_group_id = yandex_vpc_security_group.balancer.id
  }
  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["10.67.228.228/32"]
  }
}

resource "yandex_compute_instance" "web" {
  for_each    = local.backends
  name        = each.key
  hostname    = each.key
  zone        = each.key == "hw4-web-67a" ? "ru-central1-d" : local.zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 50
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-hdd"
      size     = 10
    }
  }

  network_interface {
    subnet_id          = each.key == "hw4-web-67a" ? yandex_vpc_subnet.backend_d.id : local.subnet_id
    nat                = false
    security_group_ids = [yandex_vpc_security_group.backend.id]
  }

  metadata = {
    ssh-keys = "na_biceps:${trimspace(var.ssh_public_key)}"
    user-data = <<-CLOUDINIT
      #cloud-config
      write_files:
        - path: /srv/hw4/index.html
          content: |
            Hello from ${each.key}
        - path: /etc/systemd/system/hw4-web.service
          content: |
            [Unit]
            Description=HW4 HTTP backend
            After=network.target

            [Service]
            User=nobody
            ExecStart=/usr/bin/python3 -m http.server 8080 --bind 0.0.0.0 --directory /srv/hw4
            Restart=on-failure

            [Install]
            WantedBy=multi-user.target
      runcmd:
        - [systemctl, daemon-reload]
        - [systemctl, enable, --now, hw4-web.service]
    CLOUDINIT
  }
}

resource "yandex_alb_target_group" "web" {
  name = "hw4-web-targets-67"

  dynamic "target" {
    for_each = yandex_compute_instance.web
    content {
      subnet_id  = target.value.network_interface[0].subnet_id
      ip_address = target.value.network_interface[0].ip_address
    }
  }
}

resource "yandex_alb_backend_group" "web" {
  name = "hw4-web-backends-67"

  http_backend {
    name             = "web"
    port             = 8080
    target_group_ids = [yandex_alb_target_group.web.id]
    healthcheck {
      interval            = "5s"
      timeout             = "2s"
      healthcheck_port    = 8080
      healthy_threshold   = 2
      unhealthy_threshold = 2
      http_healthcheck {
        path = "/"
      }
    }
  }
}

resource "yandex_alb_http_router" "web" {
  name = "hw4-http-router-67"
}

resource "yandex_alb_virtual_host" "web" {
  name           = "hw4-web-67"
  http_router_id = yandex_alb_http_router.web.id

  route {
    name = "web"
    http_route {
      http_route_action {
        backend_group_id = yandex_alb_backend_group.web.id
      }
    }
  }
}

resource "yandex_alb_load_balancer" "web" {
  name               = "hw4-alb-67"
  network_id         = local.network_id
  security_group_ids = [yandex_vpc_security_group.balancer.id]

  allocation_policy {
    location {
      zone_id   = local.zone
      subnet_id = local.subnet_id
    }
  }

  listener {
    name = "http"
    endpoint {
      address {
        external_ipv4_address {}
      }
      ports = [80]
    }
    http {
      handler {
        http_router_id = yandex_alb_http_router.web.id
      }
    }
  }

  depends_on = [yandex_alb_virtual_host.web]
}

output "public_ip" {
  value = yandex_alb_load_balancer.web.listener[0].endpoint[0].address[0].external_ipv4_address[0].address
}

output "backend_ips" {
  value = { for name, vm in yandex_compute_instance.web : name => vm.network_interface[0].ip_address }
}