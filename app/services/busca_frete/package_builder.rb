module BuscaFrete
  class PackageBuilder
    Package = Struct.new(:weight_kg, :length_cm, :width_cm, :height_cm, :value, keyword_init: true)
  end
end
