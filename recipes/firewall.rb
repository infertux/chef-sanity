# XXX: allow any IPv4 if nil
ssh_authorized_ips_v4 = node['sanity']['firewall']['ssh_authorized_ips_v4']
ssh_authorized_ips_v4 ||= %w(0.0.0.0/0)

# XXX: block all IPv6 if nil
ssh_authorized_ips_v6 = Array(node['sanity']['firewall']['ssh_authorized_ips_v6'])

package %w(iptables-persistent libiptc0) do
  action :purge
end

%w(iptables iptables.d).each do |dir|
  directory "/etc/#{dir}" do
    action :delete
    recursive true
  end
end

package 'nftables'

directory '/etc/nftables.d' do
  owner 'root'
  group 'root'
  mode '0500'
end

# sanity_firewall wrote rules without a final newline before 4.5.0, and nft can't parse a file included after such a
# fragment, so the check of /etc/nftables.conf below would fail until they're rebuilt after the converge (#48)
::Dir.glob('/etc/nftables.d/*.nft').each do |fragment|
  rules = ::File.read(fragment)
  next if rules.empty? || rules.end_with?("\n")

  file fragment do
    content "#{rules}\n"
  end
end

template '/etc/nftables.conf' do
  source 'firewall/nftables.conf.erb'
  owner 'root'
  group 'root'
  mode '0500'
  verify 'nft --check -f %{path}' # a configuration nft can't load would also leave no firewall at the next boot
  notifies :reload, 'service[nftables]', :immediately
  variables(
    ssh_authorized_ips_v4: ssh_authorized_ips_v4,
    ssh_authorized_ips_v6: ssh_authorized_ips_v6,
  )
end

# Debian's nftables.service flushes the whole ruleset when it stops, Docker's tables included: on Docker hosts, restart
# Docker once nftables has started again (e.g. after systemctl restart nftables) so that it adds them back. Stopping
# nftables alone leaves Docker running, and at boot Docker isn't running yet, so try-restart does nothing then.
# --no-block queues the restart instead of waiting for it from within nftables' own start job, which would deadlock.
directory '/etc/systemd/system/nftables.service.d' if node['sanity']['firewall']['docker']

systemd_unit 'nftables.service.d/sanity.conf' do
  content <<~SYSTEMD
    [Service]
    ExecStartPost=-/usr/bin/systemctl --no-block try-restart docker.service
  SYSTEMD

  verify false # XXX: drop-ins fail verification, like ssh.service.d/sanity.conf in sanity::ssh
  action node['sanity']['firewall']['docker'] ? :create : :delete
end

# Reload rather than restart to apply changes: reloading applies /etc/nftables.conf in a single transaction, which
# keeps the current rules if it fails, while restarting flushes them first and would leave no firewall at all.
# A reload does nothing when the service isn't active, so it's started here, after the configuration is written:
# starting it before would load the previous one, which can't be repaired if nft rejects it.
service 'nftables' do
  supports reload: true
  action %i(enable start)
end

# Rebuild after a successful converge, including all delayed sanity_nft actions.
# Declaring the default also clears custom.nft when the last custom rule is removed.
sanity_firewall 'default'
