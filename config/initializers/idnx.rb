# frozen_string_literal: true

require 'idnx'

# HTTPX uses the gem idnx to encode a domain with a letter that is not ASCII, such as "bücher.de".
# With the system library libidn2, idnx calls `idn2_lookup_ul`, which reads the domain in the character set
# of the locale. Ruby gives UTF-8, so libidn2 refuses such a domain when the locale is not UTF-8, for example "C".
# `idn2_lookup_u8` reads UTF-8 in each locale, and takes the same arguments. The Ruby name does not change,
# so `Idnx::Idn2.lookup` now calls that function.
# Without libidn2, idnx uses its own Ruby code, which does not read the locale. It then sets the constant `LIB`
# outside its module, so `Idnx::LIB` does not exist.
# That Ruby code keeps a capital letter, so "BÜCHER.de" gets the code of another domain. libidn2 changes
# the domain to small letters before it encodes it, and the Ruby code now does the same.
if defined?(Idnx::LIB) && Idnx::LIB.name == 'Idnx::Idn2'
  Idnx::Idn2.attach_function :idn2_lookup_ul, :idn2_lookup_u8, %i[string pointer int], :int
elsif defined?(Idnx::Ruby)
  Idnx::Ruby.singleton_class.prepend(Module.new { def lookup(hostname) = super(hostname.downcase) })
end
