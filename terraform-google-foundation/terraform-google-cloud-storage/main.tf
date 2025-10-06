locals {
  prefix       = var.prefix == null ? "" : "${var.prefix}-"
  notification = try(var.notification_config.enabled, false)
  is_multi_region    = contains(["US", "EU", "nam4", "eur4"], var.location)
  effective_rpo      = var.rpo != null && local.is_multi_region ? var.rpo : null
}

resource "google_storage_bucket" "bucket" {
  name                        = "${local.prefix}${lower(var.name)}"
  project                     = var.project_id
  location                    = var.location
  storage_class               = var.storage_class
  force_destroy               = var.force_destroy
  uniform_bucket_level_access = var.uniform_bucket_level_access
  public_access_prevention    = var.public_access_prevention
  labels                      = var.labels
  default_event_based_hold    = var.default_event_based_hold
  enable_object_retention     = var.enable_object_retention
  requester_pays              = var.requester_pays
  rpo                         = local.effective_rpo

  versioning {
    enabled = var.versioning
  }

  autoclass {
    enabled = var.autoclass == null ? false : var.autoclass
    terminal_storage_class  = var.terminal_storage_class
  }
  
  dynamic "website" {
    for_each = var.website == null ? [] : [""]

    content {
      main_page_suffix = var.website.main_page_suffix
      not_found_page   = var.website.not_found_page
    }
  }

  dynamic "encryption" {
    for_each = var.encryption_key == null ? [] : [""]

    content {
      default_kms_key_name = var.encryption_key
    }
  }

  dynamic "retention_policy" {
    for_each = var.retention_policy == null ? [] : [""]
    content {
      retention_period = var.retention_policy.retention_period
      is_locked        = var.retention_policy.is_locked
    }
  }

  dynamic "logging" {
    for_each = var.logging_config == null ? [] : [""]
    content {
      log_bucket        = var.logging_config.log_bucket
      log_object_prefix = var.logging_config.log_object_prefix
    }
  }

  dynamic "cors" {
    for_each = var.cors == null ? [] : [""]
    content {
      origin          = var.cors.origin
      method          = var.cors.method
      response_header = var.cors.response_header
      max_age_seconds = max(3600, var.cors.max_age_seconds)
    }
  }

  dynamic "custom_placement_config" {
    for_each = var.custom_placement_config == null ? [] : [var.custom_placement_config]
    content {
      data_locations = var.custom_placement_config.data_locations
    }
  }

  dynamic "soft_delete_policy" {
    for_each = var.soft_delete_policy == null ? [] : [" "]
    content {
      retention_duration_seconds = var.soft_delete_policy.retention_duration_seconds 
    } 
  }

  hierarchical_namespace {
      enabled = var.enable_hierarchical_namespace == null ? false : var.enable_hierarchical_namespace
  }

  dynamic "lifecycle_rule" {
    for_each = var.lifecycle_rules
    iterator = rule
    content {
      action {
        type          = rule.value.action.type
        storage_class = rule.value.action.storage_class
      }
      condition {
        age                        = rule.value.condition.age
        created_before             = rule.value.condition.created_before
        custom_time_before         = rule.value.condition.custom_time_before
        days_since_custom_time     = rule.value.condition.days_since_custom_time
        days_since_noncurrent_time = rule.value.condition.days_since_noncurrent_time
        matches_prefix             = rule.value.condition.matches_prefix
        matches_storage_class      = rule.value.condition.matches_storage_class
        matches_suffix             = rule.value.condition.matches_suffix
        noncurrent_time_before     = rule.value.condition.noncurrent_time_before
        num_newer_versions         = rule.value.condition.num_newer_versions
        with_state                 = rule.value.condition.with_state
        send_age_if_zero           = rule.value.condition.send_age_if_zero
        send_num_newer_versions_if_zero = rule.value.condition.send_num_newer_versions_if_zero
        send_days_since_custom_time_if_zero = rule.value.condition.send_days_since_custom_time_if_zero
        send_days_since_noncurrent_time_if_zero = rule.value.condition.send_days_since_noncurrent_time_if_zero
      }
    }
  }
}

resource "google_storage_bucket_object" "objects" {
  for_each = var.objects_to_upload

  bucket              = google_storage_bucket.bucket.id
  name                = each.value.name
  metadata            = each.value.metadata
  content             = each.value.content
  source              = each.value.source
  cache_control       = each.value.cache_control
  content_disposition = each.value.content_disposition
  content_encoding    = each.value.content_encoding
  content_language    = each.value.content_language
  content_type        = each.value.content_type
  event_based_hold    = each.value.event_based_hold
  temporary_hold      = each.value.temporary_hold
  detect_md5hash      = each.value.detect_md5hash
  storage_class       = each.value.storage_class
  kms_key_name        = each.value.kms_key_name

  dynamic "customer_encryption" {
    for_each = each.value.customer_encryption == null ? [] : [""]

    content {
      encryption_algorithm = each.value.customer_encryption.encryption_algorithm
      encryption_key       = each.value.customer_encryption.encryption_key
    }
  }

  dynamic "retention" {
    for_each = each.value.retention == null ? [] : [""]
    content {
      mode              = each.value.retention.mode
      retain_until_time = each.value.retention.retain_until_time
    }
  }
}

resource "google_storage_notification" "notification" {
  count              = local.notification ? 1 : 0
  bucket             = google_storage_bucket.bucket.name
  payload_format     = var.notification_config.payload_format
  topic              = google_pubsub_topic.topic[0].id
  custom_attributes  = var.notification_config.custom_attributes
  event_types        = var.notification_config.event_types
  object_name_prefix = var.notification_config.object_name_prefix
  depends_on         = [google_pubsub_topic_iam_binding.binding]
}
resource "google_pubsub_topic_iam_binding" "binding" {
  count   = local.notification ? 1 : 0
  topic   = google_pubsub_topic.topic[0].id
  role    = "roles/pubsub.publisher"
  members = ["serviceAccount:${var.notification_config.sa_email}"]
  project = var.project_id
}
resource "google_pubsub_topic" "topic" {
  count   = local.notification ? 1 : 0
  project = var.project_id
  name    = var.notification_config.topic_name
  labels = var.labels
  
  kms_key_name               = var.pubsubtopic_kms_key_name
  message_retention_duration = "${var.topic_message_retention_duration}s"

  dynamic "message_storage_policy" {
    for_each = var.message_storage_policy != null ? [1]:[]
    content {
      allowed_persistence_regions = var.message_storage_policy.allowed_persistence_regions
    }
  }
  
  dynamic "schema_settings" {
    for_each = var.schema_settings != null ? [1] : []
    content {
      schema   = var.schema_settings.schema
      encoding = var.schema_settings.encoding
    }
  }
  
  dynamic "ingestion_data_source_settings"  {
    for_each = var.ingestion_data_source_settings != null ? [1] : []
    content {
      dynamic "aws_kinesis" {
        for_each = var.ingestion_data_source_settings.aws_kinesis != null ? [1] : []
        content {
          stream_arn          = var.ingestion_data_source_settings.aws_kinesis.stream_arn
          consumer_arn        = var.ingestion_data_source_settings.aws_kinesis.consumer_arn
          aws_role_arn        = var.ingestion_data_source_settings.aws_kinesis.aws_role_arn
          gcp_service_account = var.ingestion_data_source_settings.aws_kinesis.gcp_service_account 
        }
      }

      dynamic "cloud_storage" {
        for_each = var.ingestion_data_source_settings.cloud_storage != null ? [1] : []
        content {
          bucket      = var.ingestion_data_source_settings.cloud_storage.bucket
          dynamic "text_format" {
            for_each = var.ingestion_data_source_settings.cloud_storage.text_format == null ? [1] : []
            content {
              delimiter = var.ingestion_data_source_settings.cloud_storage.text_format.delimiter
            }
          }
          minimum_object_create_time = var.ingestion_data_source_settings.cloud_storage.minimum_object_create_time
          match_glob                 = var.ingestion_data_source_settings.cloud_storage.match_glob
        }
      }

      dynamic "platform_logs_settings" {
        for_each = var.ingestion_data_source_settings.platform_logs_settings != null ? [1] : []
        content {
          severity = var.ingestion_data_source_settings.platform_logs_settings.severity
        }
      }
      
    }
  }

}
