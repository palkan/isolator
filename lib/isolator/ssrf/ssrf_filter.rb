# frozen_string_literal: true

module Isolator::SSRF::FilterMarker
  ::SsrfFilter::VERB_MAP.each_key do |verb|
    define_method(verb) do |*args, **options, &block|
      Isolator::SSRF.filtered { super(*args, **options, &block) }
    end
  end
end

::SsrfFilter.singleton_class.prepend(Isolator::SSRF::FilterMarker)
