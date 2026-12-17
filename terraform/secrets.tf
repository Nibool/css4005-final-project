resource "random_password" "s" {
  for_each    = toset(["db_admin", "db_app_rw", "db_app_ro", "db_repl", "secret_key", "k3s_token"])
  length      = each.key == "db_repl" ? 30 : 40
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "aws_ssm_parameter" "s" {
  for_each = toset(["db_admin", "db_app_rw", "db_app_ro", "db_repl", "secret_key", "k3s_token"])
  name     = "/${local.p}/${each.key}"
  type     = "SecureString"
  value    = random_password.s[each.key].result
}
