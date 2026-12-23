require "googleauth"

# The server's own Google login (on Cloud Run, the account it runs as), for the photos and videos (MediaStore::Gcs) and
# for Firebase (Push::Fcm). No key file exists: Google's machine beside the server, the metadata server, gives it out.
#
# Google's library asks that machine only where it recognises Google by itself: a Cloud Run service, by its settings, or
# a computer whose maker's name is Google. The live jobs worker and the one-off jobs are no Cloud Run service. And where
# it does ask, one silence after the server's first minute makes it answer "no login" until the server is started again
# (google-cloud-env 2.4, compute_metadata.rb, gce_check and post_update_existence). So it is told that this is Google,
# and that a silence says nothing about the next time.
module GoogleLogin
  def self.credentials(scope)
    env = Google::Cloud.env
    env.compute_smbios.override_product_name = "Google"
    env.compute_metadata.warmup_time = Float::INFINITY
    Google::Auth.get_application_default([ scope ])
  end
end
