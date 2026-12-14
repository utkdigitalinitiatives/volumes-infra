variable "project_name" {
  description = "Project identifier used as the resource name prefix"
  type        = string
  default     = "volumes"
}

variable "storage_prefix" {
  description = "Short token used to build the storage account name (see modules/blob-storage)"
  type        = string
  default     = "vol"
}

variable "subscription_id" {
  description = "Azure subscription ID"
  type        = string
}

variable "location" {
  description = "Azure region for resources"
  type        = string
  default     = "eastus2"
}

variable "cost_center" {
  description = "CostCenter tag applied to every resource in this stack"
  type        = string
}

# --- Remote state coordinates (shared across stacks) --------------------------

variable "tfstate_resource_group_name" {
  description = "Resource group of the Terraform state storage account, shared by the Drupal sites"
  type        = string
  default     = "lib-tfstate-rg"
}

variable "tfstate_storage_account_name" {
  description = "Shared Terraform state storage account name (created by hand; see docs/bootstrap-runbook.md step 1a)"
  type        = string
  default     = "libtfstate243bd456"
}

variable "tfstate_container_name" {
  description = "This site's blob container in the shared state account"
  type        = string
  default     = "volumes"
}

variable "use_oidc" {
  description = "Authenticate to the state backend with a GitHub OIDC token. True in CI, false for local az-cli-based runs."
  type        = bool
  default     = true
}

variable "use_azuread_auth" {
  description = "Use Entra ID auth against the state storage account instead of shared keys. Requires Storage Blob Data Contributor."
  type        = bool
  default     = true
}

# --- Image Gallery -------------------------------------------------------------
# The base image and the gallery itself are SHARED with lib-main-infra and owned
# by that repo. Only the app image definition below belongs to this project.
# See README.md > Shared base image.

variable "use_gallery_image" {
  description = "Use image from Azure Compute Gallery (false uses marketplace Rocky Linux)"
  type        = bool
  default     = false
}

variable "gallery_name" {
  description = "Name of the shared Azure Compute Gallery (owned by lib-main-infra)"
  type        = string
  default     = ""
}

variable "gallery_resource_group_name" {
  description = "Resource group containing the shared Azure Compute Gallery (owned by lib-main-infra)"
  type        = string
  default     = ""
}

variable "image_name" {
  description = "Name of this project's app image definition in the shared gallery"
  type        = string
  default     = "volumes-rocky-linux-9"
}

variable "image_version" {
  description = <<-EOT
    Version of the app image to deploy, e.g. 0.0.7, or the literal "latest" to
    resolve the newest version published to the gallery.

    Deliberately has NO default, and is deliberately absent from
    terraform.tfvars. In mccarthy-infra it once defaulted to "1.0.0" while
    tfvars pinned "0.0.4", the vanilla bootstrap image, so any manual apply that
    forgot -var would have reimaged production three builds backwards from a
    plan that looked entirely normal. A missing value stops Terraform and asks;
    a stale value says nothing. Same reasoning, and the same fix, as
    packer/variables.pkr.hcl's base_image_version.

    Every CI path passes this explicitly -- deploy-on-main-merge.yml and
    deploy-production.yml are the only two that touch this environment.

    See also check "image_version_is_newest" in main.tf, which warns when this
    is not the newest published version.
  EOT
  type        = string

  validation {
    condition     = can(regex("^([0-9]+\\.[0-9]+\\.[0-9]+|latest)$", var.image_version))
    error_message = "image_version must be a three-part version such as 0.0.7, or the literal \"latest\"."
  }
}

# --- Networking ----------------------------------------------------------------
#
# This VNet is a SPOKE. The hub is the Asimov AKS cluster, which hosts SolrCloud
# and which every library Drupal site is expected to peer with. This site does
# not peer yet -- it has no search -- but the range is allocated now so that
# adding the peering later is not also a re-address. Azure rejects peering
# between VNets with overlapping address space, and -- less obviously -- the AKS
# *service* CIDR must not overlap a peered spoke either, or reply traffic to a
# VM gets intercepted by kube-proxy as a ClusterIP.
#
# Reserved, do NOT allocate from these:
#   10.0.0.0/16     Asimov Kubernetes service CIDR (immutable)
#   10.1.0.0/16     vireo-db spoke (10.1.0.0/24 + 10.1.1.0/24), already peered
#   10.224.0.0/12   Asimov AKS node VNet
#   10.244.0.0/16   Asimov pod CIDR (Azure CNI overlay)
#   172.16.0.0/16   dns-test-rg
#
# Allocated: 10.10.0.0/16 mccarthy, 10.11.0.0/16 volumes (this repo),
# 10.20.0.0/16 lib-main. See README.md > VNet address allocation.
variable "vnet_address_space" {
  description = "Address space for the VNet. Must not overlap any other spoke or the Asimov reserved ranges."
  type        = list(string)
  default     = ["10.11.0.0/16"]
}

variable "web_subnet_prefix" {
  description = "Address prefix for the web subnet"
  type        = string
  default     = "10.11.1.0/24"
}

variable "private_endpoints_prefix" {
  description = "Address prefix for private endpoints subnet"
  type        = string
  default     = "10.11.2.0/24"
}

variable "allowed_ssh_cidr_blocks" {
  description = "CIDR blocks allowed for SSH access"
  type        = list(string)
  default = [
    "160.36.0.0/16",   # UTK campus wired
    "10.65.0.0/16",    # UTK VPN
    "10.46.0.0/15",    # UTK mod1 (10.46.x.x and 10.47.x.x)
    "216.96.128.0/17", # UTK eduroam
    "192.249.1.0/24",  # UTK campus (new range, verify exact CIDR)
  ]
}

# Load Balancer
variable "lb_dns_label" {
  description = "DNS label for Load Balancer public IP (creates <label>.<region>.cloudapp.azure.com)"
  type        = string
  default     = null
}

variable "enable_https" {
  description = "Enable HTTPS on the Load Balancer"
  type        = bool
  default     = false
}

variable "health_probe_path" {
  description = "Path for health probe endpoint"
  type        = string
  default     = "/health"
}

# VM configuration
# Burstable v2 (Basv2). Was Standard_B2s (Bs v1), which Azure has placed under
# capacity growth restrictions from 2026-07-31 and retirement on 2028-07-31.
# Standard_B2als_v2 is the same 2 vCPU / 4 GiB at a slightly lower rate.
# Longer term this moves to a D-class size (Standard_D2as_v5).
variable "vm_size" {
  description = "Size of the VM instances"
  type        = string
  default     = "Standard_B2als_v2"
}

variable "admin_username" {
  description = "Admin username for the VMs"
  type        = string
  default     = "drupaladmin"
}

variable "admin_ssh_public_key" {
  description = "SSH public key for admin access"
  type        = string
}

variable "os_disk_size_gb" {
  description = "Size of the OS disk in GB"
  type        = number
  default     = 64
}

# PostgreSQL configuration
variable "postgresql_sku" {
  description = "SKU for PostgreSQL Flexible Server"
  type        = string
  default     = "B_Standard_B1ms"
}

variable "postgresql_storage_mb" {
  description = "Storage size in MB for PostgreSQL"
  type        = number
  default     = 32768 # 32 GB minimum
}

variable "postgresql_version" {
  description = "PostgreSQL major version"
  type        = string
  default     = "18"
}

variable "db_admin_username" {
  description = "PostgreSQL administrator username"
  type        = string
  default     = "drupaladmin"
}

variable "db_name" {
  description = "Name of the Drupal database"
  type        = string
  default     = "drupal"
}

variable "db_allowed_ips" {
  description = "List of IP addresses allowed to connect to PostgreSQL"
  type        = list(string)
  default     = []
}

# Blob Storage configuration
variable "enable_vmss_blob_access" {
  description = "Enable VMSS blob access role assignment. Set false for initial deployment, true after VMSS exists."
  type        = bool
  default     = false
}

# Drupal configuration
variable "drupal_admin_password" {
  description = "Password for the Drupal admin user"
  type        = string
  sensitive   = true
  default     = null # If not provided, a random password will be generated
}

variable "drupal_site_uuid" {
  description = <<-EOT
    Fixed Drupal site UUID for config sync. MUST equal the `uuid` in the app
    repo's config/system.site.yml.

    Do not generate a fresh one: the value already exists, created when the site
    was first installed and captured by `drush config:export`. Drupal refuses to
    import config whose source UUID differs from the target site's, so cloud-init
    installs a throwaway site and immediately overwrites its UUID with this value
    before running config:import. If the app repo is ever reinstalled and
    re-exported the UUID changes and this must change with it.
  EOT
  type        = string
  # No default - must be read from the app repo, per site.
}

variable "drupal_install_profile" {
  description = <<-EOT
    Drupal install profile used for the first-boot `drush site:install`.

    MUST equal the `profile:` key in the app repo's config/core.extension.yml.
    Drupal will not let config import change the install profile, so a mismatch
    fails config:import on the first production boot -- the one boot where the
    database is empty and site:install actually runs.

    volumes uses `minimal`; lib-main uses `standard`.
  EOT
  type        = string
  default     = "minimal"
}

# --- First-boot install identity ------------------------------------------------
# Used only by the first-boot `drush site:install`, the one boot where the
# database is empty. Defaults are the volumes devs' choices (2026-10-14).
#
# The site name and site mail also live in the app repo's config/system.site.yml,
# which config:import re-asserts on every later boot, so keep the two in step.
# The admin account's username and mail are content, not config: nothing
# re-asserts them, so changing these after the first install does nothing.
#
# All four are written inside double quotes in a shell script, so the
# validations reject anything that could break out of them.

variable "drupal_site_name" {
  description = "Site name for the first-boot site:install. Must match `name` in the app repo's config/system.site.yml."
  type        = string
  default     = "Volumes | UTK Libraries"

  validation {
    condition     = can(regex("^[^\"$`\\\\]+$", var.drupal_site_name))
    error_message = "drupal_site_name must not contain a double quote, $, backtick or backslash."
  }
}

variable "drupal_site_mail" {
  description = "Site email address for the first-boot site:install. Must match `mail` in the app repo's config/system.site.yml."
  type        = string
  default     = "librarieswebsite@utk.edu"

  validation {
    condition     = can(regex("^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$", var.drupal_site_mail))
    error_message = "drupal_site_mail must be a plain email address."
  }
}

variable "drupal_admin_username" {
  description = "Username of the super user (uid 1) created by the first-boot site:install."
  type        = string
  default     = "admin"

  validation {
    condition     = can(regex("^[A-Za-z0-9._@-]+$", var.drupal_admin_username))
    error_message = "drupal_admin_username may contain only letters, digits, '.', '_', '@' and '-'."
  }
}

variable "drupal_admin_mail" {
  description = "Email address of the super user (uid 1) created by the first-boot site:install."
  type        = string
  default     = "librarieswebsite@utk.edu"

  validation {
    condition     = can(regex("^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$", var.drupal_admin_mail))
    error_message = "drupal_admin_mail must be a plain email address."
  }
}

variable "domain_name" {
  description = "Domain name for TLS certificate (e.g., libdev1.lib.utk.edu)"
  type        = string
  default     = null
}

variable "public_ip_id" {
  description = "Existing Azure public IP resource ID for the Load Balancer. If null, a new IP is created."
  type        = string
  default     = null
}

# --- Media SAS window ----------------------------------------------------------
# Read-only SAS handed to the Apache reverse proxy so it can serve blob media.
# Fixed dates rather than timestamp()/timeadd(), which would reissue the token on
# every plan. Roll media_sas_expiry before it lapses.

variable "media_sas_start" {
  description = "Start of the read-only media SAS validity window (RFC 3339 UTC)"
  type        = string
  default     = "2026-01-01T00:00:00Z"
}

variable "media_sas_expiry" {
  description = "Expiry of the read-only media SAS validity window (RFC 3339 UTC). Media stops being served after this date."
  type        = string
  default     = "2028-01-01T00:00:00Z"
}
