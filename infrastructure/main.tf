resource "aws_sqs_queue" "jobs" {
  name = "jobs"
}

resource "aws_s3_bucket" "pipeline" {
  bucket = "irsa-pipeline"
}

# ---------- node ----------

data "aws_iam_policy_document" "trust_node" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "oidc.irsa.local:sub"
      values   = ["system:serviceaccount:${var.namespace}:node-sa"]
    }
    condition {
      test     = "StringEquals"
      variable = "oidc.irsa.local:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name               = "node-app-role"
  assume_role_policy = data.aws_iam_policy_document.trust_node.json
}

data "aws_iam_policy_document" "perm_node" {
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.jobs.arn]
  }
}

resource "aws_iam_role_policy" "node" {
  name   = "node-app-policy"
  role   = aws_iam_role.node.id
  policy = data.aws_iam_policy_document.perm_node.json
}

# ---------- go ----------

data "aws_iam_policy_document" "trust_go" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "oidc.irsa.local:sub"
      values   = ["system:serviceaccount:${var.namespace}:go-sa"]
    }
    condition {
      test     = "StringEquals"
      variable = "oidc.irsa.local:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "go" {
  name               = "go-app-role"
  assume_role_policy = data.aws_iam_policy_document.trust_go.json
}

data "aws_iam_policy_document" "perm_go" {
  statement {
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
    resources = [aws_sqs_queue.jobs.arn]
  }
  statement {
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.pipeline.arn}/processed/*"]
  }
}

resource "aws_iam_role_policy" "go" {
  name   = "go-app-policy"
  role   = aws_iam_role.go.id
  policy = data.aws_iam_policy_document.perm_go.json
}

# ---------- python ----------

data "aws_iam_policy_document" "trust_python" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "oidc.irsa.local:sub"
      values   = ["system:serviceaccount:${var.namespace}:python-sa"]
    }
    condition {
      test     = "StringEquals"
      variable = "oidc.irsa.local:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "python" {
  name               = "python-app-role"
  assume_role_policy = data.aws_iam_policy_document.trust_python.json
}

data "aws_iam_policy_document" "perm_python" {
  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.pipeline.arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["processed/*", "processed/"]
    }
  }
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.pipeline.arn}/processed/*"]
  }
}

resource "aws_iam_role_policy" "python" {
  name   = "python-app-policy"
  role   = aws_iam_role.python.id
  policy = data.aws_iam_policy_document.perm_python.json
}

# ---------- outputs ----------

output "queue_url" {
  value = "http://localstack:4566/000000000000/${aws_sqs_queue.jobs.name}"
}

output "bucket" {
  value = aws_s3_bucket.pipeline.id
}
