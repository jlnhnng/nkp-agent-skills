output "image_ext_ids" {
  description = "Prism Central external IDs of the imported images, keyed by image id"
  value       = { for k, v in nutanix_images_v2.image : k => v.id }
}
