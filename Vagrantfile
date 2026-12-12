Vagrant.configure("2") do |config|
  config.vm.box = "debian/bookworm64"

  { "dns" => "192.168.57.5",
    "negocio" => "192.168.57.7",
    "ldap" => "192.168.57.8" }.each do |nombre, ip|
    config.vm.define nombre do |m|
      m.vm.hostname = nombre
      m.vm.network "private_network", ip: ip
      m.vm.provision "shell", path: "scripts/#{nombre}.sh"
    end
  end
end
