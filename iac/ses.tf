variable "notification_email" {
  description = "Verified SafeStock notification email"
  type        = string
}

resource "aws_ses_email_identity" "safestock" {
  email = var.notification_email
}

output "notification_email" {
  value = aws_ses_email_identity.safestock.email
}