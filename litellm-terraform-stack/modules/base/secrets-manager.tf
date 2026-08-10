###############################################################################
# Secrets Manager: LiteLLM master/salt keys
###############################################################################
# Generate random strings for master and salt.
# Skipped when an existing key is supplied (blue/green migration): the salt key
# encrypts credentials stored in the DB and LiteLLM has no salt-key rotation path,
# so it must be carried over when reusing an existing database.
resource "random_password" "litellm_master" {
  count   = var.existing_litellm_master_key == "" ? 1 : 0
  length  = 21
  special = false
}

resource "random_password" "litellm_salt" {
  count   = var.existing_litellm_salt_key == "" ? 1 : 0
  length  = 21 # Reduced by 3 to account for "sk-" prefix
  special = false
}


# Create a secret (the "shell" or "container" for the key)
resource "aws_secretsmanager_secret" "litellm_master_salt" {
  name_prefix = "LiteLLMMasterSalt-"
  recovery_window_in_days = 0
}

locals {
  litellm_master_key = var.existing_litellm_master_key != "" ? var.existing_litellm_master_key : "sk-${random_password.litellm_master[0].result}"
  litellm_salt_key   = var.existing_litellm_salt_key != "" ? var.existing_litellm_salt_key : "sk-${random_password.litellm_salt[0].result}"
}

# Store the generated values
resource "aws_secretsmanager_secret_version" "litellm_master_salt_ver" {
  secret_id = aws_secretsmanager_secret.litellm_master_salt.id

  secret_string = jsonencode({
    LITELLM_MASTER_KEY = local.litellm_master_key
    LITELLM_SALT_KEY   = local.litellm_salt_key
  })
}

###############################################################################
# Construct DB URLs from existing Secrets Manager password
###############################################################################
# For demonstration, parse the JSON from data sources (the RDS secrets).
# Adjust keys if your secrets structure differ.

locals {
  litellm_db_password     = jsondecode(aws_secretsmanager_secret_version.db_secret_main_version.secret_string).password
}

resource "aws_secretsmanager_secret" "db_url_secret" {
  name_prefix = "DBUrlSecret-"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "db_url_secret_ver" {
  secret_id = aws_secretsmanager_secret.db_url_secret.id

  secret_string = "postgresql://llmproxy:${local.litellm_db_password}@${aws_db_instance.database.endpoint}/litellm"
}