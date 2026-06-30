# ─────────────────────────────────────────
# Valeurs du PoC AAAH — Smartovate 2026
# Ne jamais committer ce fichier avec des
# secrets (Access Keys, tokens, etc.)
# ─────────────────────────────────────────

aws_region   = "eu-west-1"
project_name = "aaah"
environment  = "poc"

vpc_cidr           = "10.0.0.0/16"
availability_zones = ["eu-west-1a", "eu-west-1b"]
public_subnets     = ["10.0.1.0/24", "10.0.2.0/24"]
private_subnets    = ["10.0.10.0/24", "10.0.11.0/24"]

alert_email = "omarhass75@gmail.com"
