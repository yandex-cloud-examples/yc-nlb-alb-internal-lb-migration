# Infrastructure for the Yandex Application Load Balancer
#
# RU: https://yandex.cloud/ru/docs/tutorials/security/migration-from-nlb-to-alb/nlb-with-target-resource-vm/terraform
# EN: https://yandex.cloud/en/docs/tutorials/security/migration-from-nlb-to-alb/nlb-with-target-resource-vm/terraform

# Specify the following settings:
locals {
  # The following settings are to be specified by the user. Change them as you wish.
  domain_name        = "" # Domain name of your service
  network_id         = "" # ID of the network where the VMs are located
  ip_address_int_nlb = "" # IP address of the internal Network Load Balancer
  zone_1             = "" # First availability zone
  zone_2             = "" # Second availability zone
  zone_3             = "" # Third availability zone
  certificate        = "" # Path to a file with a certificate
  private_key        = "" # Path to a file with a private key

  # The following settings are predefined. Change them only if necessary.
  network_name        = "alb-network"        # Network name
  subnet_1_name       = "alb-subnet-1"       # Subnet-1 name
  subnet_2_name       = "alb-subnet-2"       # Subnet-2 name
  subnet_3_name       = "alb-subnet-3"       # Subnet-3 name
  security_group_name = "alb-security-group" # Security group name
  static_address_name = "alb-static-address" # Static address name
  target_group_name   = "alb-target-group"   # Target group name
  backend_group_name  = "alb-backend-group"  # Backend group name
  backend_name        = "alb-backend"        # Backend name
  router_name         = "alb-router"         # HTTP router name
  host_name           = "alb-host"           # Virtual host name
  route_name          = "alb-route"          # Route name
  alb_name            = "alb"                # Application Load Balancer name
  listener_http_name  = "alb-listener-http"  # HTTP protocol listener name
  listener_https_name = "alb-listener-https" # HTTPS protocol listener name
  sws_profile_name    = "sws-profile"        # Security profile name
  cert_name           = "user-certificate"   # User certificate name
}

# Network infrastructure

resource "yandex_vpc_subnet" "alb-subnet-1" {
  description    = "Subnet-1 in the ${local.zone_1} availability zone for Application Load Balancer network"
  name           = local.subnet_1_name
  zone           = local.zone_1
  network_id     = local.network_id
  v4_cidr_blocks = ["10.51.0.0/16"]
}

resource "yandex_vpc_subnet" "alb-subnet-2" {
  description    = "Subnet-2 in the ${local.zone_2} availability zone for Application Load Balancer network"
  name           = local.subnet_2_name
  zone           = local.zone_2
  network_id     = local.network_id
  v4_cidr_blocks = ["10.52.0.0/16"]
}

resource "yandex_vpc_subnet" "alb-subnet-3" {
  description    = "Subnet-3 in the ${local.zone_3} availability zone for Application Load Balancer network"
  name           = local.subnet_3_name
  zone           = local.zone_3
  network_id     = local.network_id
  v4_cidr_blocks = ["10.53.0.0/16"]
}

resource "yandex_vpc_security_group" "alb-security-group" {
  description = "Security group for the Application Load Balancer"
  name        = local.security_group_name
  network_id  = local.network_id

  ingress {
    description    = "Ext-http"
    protocol       = "TCP"
    v4_cidr_blocks = ["0.0.0.0/0"]
    port           = 80
  }

  ingress {
    description    = "Ext-https"
    protocol       = "TCP"
    v4_cidr_blocks = ["0.0.0.0/0"]
    port           = 443
  }

  ingress {
    description       = "Healthchecks"
    protocol          = "TCP"
    predefined_target = "loadbalancer_healthchecks"
    port              = 30080
  }

  egress {
    description    = "Allow all outgoing traffic"
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
    from_port      = 0
    to_port        = 65535
  }
}

resource "yandex_vpc_address" "static-address" {
  description = "Static public IP address for the Application Load Balancer"
  name        = "alb-static-address"
  external_ipv4_address {
    zone_id                  = local.zone_1
    ddos_protection_provider = "qrator"
  }
}

# Infrastructure for the Certificate Manager

resource "yandex_cm_certificate" "user-certificate" {
  description = "Custom TLS Certificate"
  name        = local.cert_name

  self_managed {
    certificate = file(local.certificate)
    private_key = file(local.private_key)
  }
}

# Infrastructure for the Smart Web Security

resource "yandex_sws_security_profile" "sws-profile" {
  description    = "Security profile for the Application Load Balancer"
  name        = local.sws_profile_name
  default_action = "ALLOW"
  disallow_data_processing = false

  security_rule {
    description = "Smart protection is enabled in full mode"
    name        = "smart-protection-rule"
    dry_run     = true
    priority    = 999900
    smart_protection {
      mode = "FULL"
    }
  }
}

# Infrastructure for the Application Load Balancer

resource "yandex_alb_target_group" "alb-target-group" {
  description = "Target group for the Application Load Balancer"
  name        = local.target_group_name

  target {
    ip_address = "10.129.0.21"
    subnet_id  = "e2l963gkhobo8879rphv"
  }
  target {
    ip_address = "10.128.0.8"
    subnet_id  = "e9bp8qmchqh286a6f8u1"
  }
}

resource "yandex_alb_backend_group" "alb-backend-group" {
  description = "Backend group for the Application Load Balancer"
  name        = local.backend_group_name

  http_backend {
    name             = local.backend_name
    target_group_ids = [yandex_alb_target_group.alb-target-group.id]
    port             = 80
  }
}

resource "yandex_alb_http_router" "alb-router" {
  description = "HTTP router for the Application Load Balancer"
  name        = local.router_name
}

# Virtual host for the HTTP router
resource "yandex_alb_virtual_host" "alb-host" {
  name           = local.host_name
  authority      = [local.domain_name]
  http_router_id = yandex_alb_http_router.alb-router.id

  route {
    name = local.route_name
    http_route {
      http_match {
        path {
          prefix = "/"
        }
      }
      http_route_action {
        backend_group_id = yandex_alb_backend_group.alb-backend-group.id
      }
    }
  }

  route_options {
    security_profile_id = yandex_sws_security_profile.sws-profile.id
  }
}

resource "yandex_alb_load_balancer" "alb" {
  description        = "Application Load Balancer"
  name               = local.alb_name
  network_id         = local.network_id
  security_group_ids = [yandex_vpc_security_group.alb-security-group.id]

  allocation_policy {
    location {
      zone_id   = local.zone_1
      subnet_id = yandex_vpc_subnet.alb-subnet-1.id
    }
    location {
      zone_id   = local.zone_2
      subnet_id = yandex_vpc_subnet.alb-subnet-2.id
    }
    location {
      zone_id   = local.zone_3
      subnet_id = yandex_vpc_subnet.alb-subnet-3.id
    }
  }

  listener {
    name = local.listener_http_name
    endpoint {
      address {
        external_ipv4_address {
          address = yandex_vpc_address.static-address.external_ipv4_address[0].address
        }
      }
      ports = [80]
    }
    http {
      redirects {
        http_to_https = true
      }
    }
  }

  listener {
    name = local.listener_https_name
    endpoint {
      address {
        external_ipv4_address {
          address = yandex_vpc_address.static-address.external_ipv4_address[0].address
        }
      }
      ports = [443]
    }
    tls {
      default_handler {
        certificate_ids = [yandex_cm_certificate.user-certificate.id]
        http_handler {
          http_router_id = yandex_alb_http_router.alb-router.id
        }
      }
    }
  }
}
