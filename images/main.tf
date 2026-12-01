terraform {
  required_version = ">= 1.8.0"

  required_providers {
    nutanix = {
      source  = "nutanix/nutanix"
      version = ">= 2.4.0"
    }
  }
}

provider "nutanix" {
  username = var.nutanix_user
  password = var.nutanix_password
  endpoint = var.nutanix_endpoint
  port     = var.nutanix_port
  insecure = var.nutanix_insecure
}

data "nutanix_clusters_v2" "cluster" {
  filter = "name eq '${var.prism_element_cluster_name}'"
}

locals {
  cluster_ext_id = data.nutanix_clusters_v2.cluster.cluster_entities[0].ext_id
}

# Prism Central pulls each image directly from its URL, so the URLs must be
# reachable from Prism Central (not necessarily from this machine).
resource "nutanix_images_v2" "image" {
  for_each = var.images

  name        = each.value.name
  description = "Imported by OpenTofu for the NKP deployment"
  type        = "DISK_IMAGE"

  source {
    url_source {
      url                       = each.value.url
      should_allow_insecure_url = var.allow_insecure_url
    }
  }

  cluster_location_ext_ids = [local.cluster_ext_id]
}
