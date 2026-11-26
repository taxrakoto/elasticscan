provider "aws" {
  region = var.aws_region

  # Modules tag resources explicitly. Provider-wide defaults would also tag IAM
  # policies, which this playground does not permit (iam:TagPolicy).
}

data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }
}
