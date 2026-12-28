# frozen_string_literal: true

require 'idnx'

# HTTPX uses the gem idnx to encode a domain with a letter that is not ASCII, such as "bücher.de".
# With the system library libidn2, idnx calls `idn2_lookup_ul`, which reads the domain in the character set
# of the locale. Ruby gives UTF-8, so libidn2 refuses such a domain when the locale is not UTF-8, for example "C".
# `idn2_lookup_u8` reads UTF-8 in each locale, and takes the same arguments. The Ruby name does not change,
# so `Idnx::Idn2.lookup` now calls that function.
# Without libidn2, idnx uses its own Ruby code, which does not read the locale. It then sets the constant `LIB`
# outside its module, so `Idnx::LIB` does not exist.
# That Ruby code only encodes the domain. libidn2 first maps each character as the Unicode standard UTS 46 says:
# "BÜCHER.de" becomes "bücher.de", and a full-width letter becomes an ASCII letter. Without that step,
# such a domain gets the code of another domain. The gem uri-idna has the tables of UTS 46, so it does the work
# of that Ruby code. It makes two attempts, as idnx does with libidn2: the second one uses the transitional rules.
# With the flags that idnx gives, libidn2 does not check the Bidi rule, so the gem does not check it.
# These differences stay. In a label with "ß" or "ς" and a symbol that IDNA 2008 refuses, such as an emoji,
# libidn2 changes the letter to "ss" or "σ". The gem keeps the letter, as UTS 46 says.
# In a label with only ASCII characters, libidn2 accepts an underscore, and other ASCII characters that are not
# a letter, a digit or a hyphen. It also accepts an empty label before the last label, as in "a..de".
# The gem refuses both. Twingly refuses a host with such a label before HTTPX encodes it
# (Feed#requestable_url?).
if defined?(Idnx::LIB) && Idnx::LIB.name == 'Idnx::Idn2'
  Idnx::Idn2.attach_function :idn2_lookup_ul, :idn2_lookup_u8, %i[string pointer int], :int
elsif defined?(Idnx::Ruby)
  require 'uri/idna'

  Idnx::Ruby.singleton_class.prepend(Module.new do
    def lookup(hostname)
      URI::IDNA.to_ascii(hostname, check_bidi: false)
    rescue URI::IDNA::Error
      URI::IDNA.to_ascii(hostname, check_bidi: false, transitional_processing: true)
    end
  end)
end
