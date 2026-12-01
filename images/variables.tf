variable "nutanix_user" {
  description = "Prism Central username"
  type        = string
  default     = "admin"
}

variable "nutanix_password" {
  description = "Prism Central password"
  type        = string
  sensitive   = true
}

variable "nutanix_endpoint" {
  description = "Prism Central IP address or hostname"
  type        = string
}

variable "nutanix_port" {
  description = "Prism Central HTTPS port"
  type        = number
  default     = 9440
}

variable "nutanix_insecure" {
  description = "Skip TLS certificate verification"
  type        = bool
  default     = false
}

variable "prism_element_cluster_name" {
  description = "Prism Element cluster that should hold the images"
  type        = string
}

variable "images" {
  description = "Images to import, keyed by a short id. Each entry needs the image name and the URL Prism Central downloads it from."
  type = map(object({
    name = string
    url  = string
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in var.images : can(regex("^https?://", v.url))])
    error_message = "Every image url must start with http:// or https://."
  }
}

variable "allow_insecure_url" {
  description = "Allow Prism Central to download from URLs with untrusted TLS certificates"
  type        = bool
  default     = false
}
