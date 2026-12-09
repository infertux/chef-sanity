# Docker Engine from Docker's own repository, see https://docs.docker.com/engine/install/debian/
# sanity::firewall and sanity::os_hardening let its containers through when node['sanity']['docker'] is true.
apt_repository 'docker' do
  uri 'https://download.docker.com/linux/debian'
  key 'https://download.docker.com/linux/debian/gpg'
  distribution node['lsb']['codename'] || raise('no codename')
  components %w(stable)
end

package %w(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)
