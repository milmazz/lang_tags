defmodule LangTags.Tag do
  @moduledoc """
  Tags registered according to the rules in [RFC3066](https://tools.ietf.org/html/rfc3066)

  Please note that this *tags*  appears in records whose *type* is either 'grandfathered'
   or 'redundant' and contains a tag registered under [RFC3066](https://tools.ietf.org/html/rfc3066).

   For more information, see [section 2.2.8](https://tools.ietf.org/html/bcp47#section-2.2.8)
  """

  alias LangTags.Registry
  alias LangTags.SubTag

  @typedoc """
  A single validation failure.

  `:code` identifies the rule that was broken, `:subtag` is the offending
  code (or the whole tag, for `:deprecated`), and `:message` is a
  human-readable description.
  """
  @type error :: %{code: atom, subtag: String.t(), message: String.t()}

  # Canonical subtag order from the RFC 5646 ABNF:
  # language-extlang-script-region-variant
  @ranks %{"language" => 0, "extlang" => 1, "script" => 2, "region" => 3, "variant" => 4}

  @singular_types [
    {"language", :extra_language},
    {"extlang", :extra_extlang},
    {"script", :extra_script},
    {"region", :extra_region}
  ]

  @doc """
  Creates a new tag as a map

  ## Examples

      iex> LangTags.Tag.new("en-gb-oed")
      %{"Record" => %{"Added" => "2003-07-09", "Deprecated" => "2015-04-17",
          "Description" => ["English, Oxford English Dictionary spelling"],
          "Preferred-Value" => "en-GB-oxendict", "Tag" => "en-gb-oed",
          "Type" => "grandfathered"}, "Tag" => "en-gb-oed"}

  """
  @spec new(String.t()) :: map
  def new(tag) do
    # Lowercase for consistency (case is only a formatting
    # convention, not a standard requirement). Only ASCII is lowercased: a
    # tag is made of ASCII letters and digits, and Unicode lowercasing would
    # turn KELVIN SIGN into a "k" that the tag never contained.
    tag = tag |> String.trim() |> String.downcase(:ascii)

    # Most tags are neither grandfathered nor redundant, so a miss here is the
    # common case and must not go through an exception.
    case Registry.fetch_tag(tag) do
      {:ok, record} -> %{"Tag" => tag, "Record" => record}
      :error -> %{"Tag" => tag}
    end
  end

  @doc """
  If the tag is listed as *deprecated* or *redundant* it might have a preferred value. This method returns a tag as a map if so.

  ## Examples

      iex> LangTags.Tag.preferred("i-klingon")
      %{"Tag" => "tlh"}
      iex> "zh-cmn-Hant" |> LangTags.Tag.new() |> LangTags.Tag.preferred()
      %{"Tag" => "cmn-hant"}

  """
  @spec preferred(map | String.t()) :: map | nil
  def preferred(tag) when is_binary(tag), do: tag |> new() |> preferred()

  def preferred(tag) when is_map(tag) do
    preferred = tag["Record"]["Preferred-Value"]

    if preferred, do: new(preferred)
  end

  @doc """
  Returns the tag in canonical form, as a tag map.

  Where `preferred/1` only replaces a tag that is registered as a whole, this
  follows [RFC 5646 section 4.5](https://tools.ietf.org/html/rfc5646#section-4.5)
  and also repairs the subtags inside a tag:

    * a grandfathered or redundant tag is replaced by its preferred value
    * each subtag is replaced by its preferred value, so `iw` becomes `he`
      and the region `BU` becomes `MM`
    * a language followed by one of its extlangs is replaced by the extlang's
      preferred language, so `zh-yue` becomes `yue`
    * extension sequences are ordered by their singleton, with the private-use
      sequence kept last

  Anything without a preferred value is left as it is, including subtags that
  are not registered and those that were deprecated without a replacement. The
  result is therefore not guaranteed to be valid; pass it to `errors/1` to
  find out. A script that merely restates the language's default is kept as
  well, since removing it is not part of canonicalization.

  Deprecation is the only problem this repairs. Whatever else `errors/1`
  reports for a tag, it reports for the canonical form too:

    * an extlang is only collapsed under the language the registry gives as
      its prefix, and only when it is the tag's one extlang, so `en-yue` and
      `zh-yue-cmn` are left as they are
    * a tag with an empty subtag, or with a character other than an ASCII
      letter or digit, cannot be split into subtags and is returned as given

  A deprecated variant can stand for more than itself. The registry gives
  `heploc` the prefix `ja-Latn-hepburn` and the preferred value `alalc97`, so
  under that prefix `hepburn` goes with it: `ja-Latn-hepburn-heploc` becomes
  `ja-Latn-alalc97`. Elsewhere only the variant itself is replaced.

  ## Examples

      iex> "iw-IL" |> LangTags.Tag.canonicalize() |> LangTags.Tag.format()
      "he-IL"
      iex> "zh-yue-HK" |> LangTags.Tag.canonicalize() |> LangTags.Tag.format()
      "yue-HK"
      iex> "en-u-ca-buddhist-t-fr" |> LangTags.Tag.canonicalize() |> LangTags.Tag.format()
      "en-t-fr-u-ca-buddhist"
      iex> LangTags.Tag.canonicalize("i-klingon")
      %{"Tag" => "tlh"}
      iex> "ja-Latn-hepburn-heploc" |> LangTags.Tag.canonicalize() |> LangTags.Tag.format()
      "ja-Latn-alalc97"

  """
  @spec canonicalize(map | String.t()) :: map
  def canonicalize(tag) when is_binary(tag), do: tag |> new() |> canonicalize()

  def canonicalize(tag) when is_map(tag) do
    case tag["Record"] do
      %{"Preferred-Value" => preferred} -> preferred |> new() |> canonicalize()
      # Registered whole and never decomposed, so there is nothing to repair.
      %{"Type" => "grandfathered"} -> tag
      _redundant_or_unregistered -> canonicalize_subtags(tag)
    end
  end

  defp canonicalize_subtags(tag) do
    subtags = String.split(tag["Tag"], "-")

    # The same test `errors/1` applies before it decomposes a tag: with an
    # empty subtag or a stray character there is no telling which part was
    # meant to be what.
    if Enum.all?(subtags, &(&1 != "" and alphanumeric?(&1))) do
      {codes, rest} = Enum.split_while(subtags, &(String.length(&1) > 1))

      codes =
        codes
        |> Enum.with_index()
        |> Enum.map(fn {code, i} -> classify(code, i) end)
        |> collapse_extlang()
        |> merge_variants()
        |> Enum.map(&preferred_code/1)

      sequences =
        rest
        |> chunk_by_singleton()
        |> Enum.sort_by(fn {singleton, _subtags} -> {singleton == "x", singleton} end)
        |> Enum.flat_map(fn {singleton, subtags} -> [singleton | subtags] end)

      # Replacing a subtag can spell out a tag that is registered, and
      # deprecated, in its own right: "sgn-DD" becomes "sgn-DE", whose
      # preferred value is "gsg".
      case new(Enum.join(codes ++ sequences, "-")) do
        %{"Record" => %{"Preferred-Value" => _preferred}} = replaced -> canonicalize(replaced)
        replaced -> replaced
      end
    else
      tag
    end
  end

  # The canonical form of a tag contains no extlang: "zh-yue" is "yue". The
  # extlang only stands in for its preferred language under the prefix the
  # registry gives it, so "en-yue" is left alone. So is a tag with a second
  # extlang, which is an error that collapsing the first would hide: "yue-cmn"
  # reads as a language and its one extlang.
  defp collapse_extlang([%{type: "language", code: language}, %{type: "extlang", code: extlang} | rest] = classified) do
    with false <- Enum.any?(rest, &(&1.type == "extlang")),
         %{"Preferred-Value" => preferred, "Prefix" => prefixes} <- Registry.subtag(extlang, "extlang"),
         true <- language in Enum.map(prefixes, &String.downcase/1) do
      [%{code: String.downcase(preferred), type: "language", known?: true} | rest]
    else
      _kept -> classified
    end
  end

  defp collapse_extlang(classified), do: classified

  # Replacing a deprecated variant can make another variant redundant, which
  # is then dropped rather than left to turn up twice. A tag that already
  # repeats a variant is in error, and is only given the plain replacement so
  # that the error is still there to report.
  defp merge_variants(classified) do
    variants = for %{type: "variant", code: code} <- classified, do: code

    if variants == Enum.uniq(variants) do
      codes = Enum.map(classified, & &1.code)
      redundant = Enum.flat_map(variants, &redundant_variants(&1, codes, variants))

      Enum.reject(classified, &(&1.type == "variant" and &1.code in redundant))
    else
      classified
    end
  end

  defp redundant_variants(variant, codes, variants) do
    case Registry.subtag(variant, "variant") do
      %{"Preferred-Value" => preferred} = record ->
        # The replacement is already in the tag, so the deprecated variant
        # only has to go.
        itself = if String.downcase(preferred) in variants, do: [variant], else: []

        # The replacement stands for the whole prefix. The registry gives
        # 'heploc' the prefix "ja-Latn-hepburn" and the preferred value
        # 'alalc97', and notes that the preferred tag is "ja-Latn-alalc97":
        # under that prefix 'hepburn' goes too.
        itself ++ Enum.flat_map(record["Prefix"] || [], &prefix_subtags(&1, codes))

      _no_preferred_value ->
        []
    end
  end

  # The subtags of a prefix, when the tag is under it: it opens with the
  # prefix's language and carries the rest of its subtags.
  defp prefix_subtags(prefix, [language | rest]) do
    case prefix |> String.downcase() |> String.split("-") do
      [^language | subtags] -> if subtags -- rest == [], do: subtags, else: []
      _another_language -> []
    end
  end

  # An extlang that was not collapsed is not under its prefix, and its
  # preferred value is a language, which cannot stand in its place.
  defp preferred_code(%{type: type, code: code}) when type in [nil, "extlang"], do: code

  defp preferred_code(%{type: type, code: code}) do
    case Registry.subtag(code, type) do
      %{"Preferred-Value" => preferred} -> String.downcase(preferred)
      _no_preferred_value -> code
    end
  end

  @doc """
  Returns a list of subtags making up the tag, as `Subtag` maps.

  Note that if the tag is *grandfathered* the result will be an empty list

  ## Examples

      iex> LangTags.Tag.subtags("en-gb-oed")
      []
      iex> LangTags.Tag.subtags("az-arab")
      LangTags.Tag.subtags("az-arab")

  """
  @spec subtags(map | String.t()) :: [map] | []
  def subtags(tag) when is_map(tag), do: process_subtags(tag, tag["Record"]["Type"])
  def subtags(tag) when is_binary(tag), do: tag |> new() |> subtags()

  @doc """
  Returns the extension sequences of the tag, keyed by their singleton.

  Extensions are the part of a tag that `subtags/1` does not report, since
  they are not registered subtags. The private-use sequence introduced by
  `x` is not an extension and is returned by `private_use/1` instead.

  For more information, see [RFC 5646 section 2.2.6](https://tools.ietf.org/html/rfc5646#section-2.2.6).

  ## Examples

      iex> LangTags.Tag.extensions("en-t-en-u-ca-buddhist")
      %{"t" => ["en"], "u" => ["ca", "buddhist"]}
      iex> LangTags.Tag.extensions("en-US")
      %{}

  """
  @spec extensions(map | String.t()) :: %{optional(String.t()) => [String.t()]}
  def extensions(tag) when is_map(tag), do: process_extensions(tag, tag["Record"]["Type"])
  def extensions(tag) when is_binary(tag), do: tag |> new() |> extensions()

  @doc """
  Returns the subtags of the tag's private-use sequence, without the `x` singleton.

  For more information, see [RFC 5646 section 2.2.7](https://tools.ietf.org/html/rfc5646#section-2.2.7).

  ## Examples

      iex> LangTags.Tag.private_use("en-x-priv-more")
      ["priv", "more"]
      iex> LangTags.Tag.private_use("en-US")
      []

  """
  @spec private_use(map | String.t()) :: [String.t()]
  def private_use(tag) when is_map(tag), do: process_private_use(tag, tag["Record"]["Type"])
  def private_use(tag) when is_binary(tag), do: tag |> new() |> private_use()

  @doc """
  Shortcut for `find/2` with a `language` filter

  ## Examples

      iex> LangTags.Tag.language("az-arab")
      %{"Record" => %{"Added" => "2005-10-16", "Description" => ["Azerbaijani"],
        "Scope" => "macrolanguage", "Subtag" => "az", "Type" => "language"},
        "Subtag" => "az"}

  """
  @spec language(map | String.t()) :: map
  def language(tag) when is_map(tag), do: find(tag, "language")
  def language(tag) when is_binary(tag), do: tag |> new() |> language()

  @doc """
  Shortcut for `find/2` with a `region` filter

  ## Examples

      iex> LangTags.Tag.region("en-gb-oeb")["Record"]["Description"] == ["United Kingdom"]
      true

  """
  @spec region(map | String.t()) :: map
  def region(tag) when is_map(tag), do: find(tag, "region")
  def region(tag) when is_binary(tag), do: tag |> new() |> region()

  @doc """
  Shortcut for `find/2` with a `script` filter

  ## Examples

      iex> LangTags.Tag.script("az-arab")
      %{"Record" => %{"Added" => "2005-10-16", "Description" => ["Arabic"],
        "Subtag" => "arab", "Type" => "script"}, "Subtag" => "arab"}

  """
  @spec script(map | String.t()) :: map
  def script(tag) when is_map(tag), do: find(tag, "script")
  def script(tag) when is_binary(tag), do: tag |> new() |> script()

  @doc """
  Find a subtag of the given type from those making up the tag.

  ## Examples

      iex> LangTags.Tag.find("az-arab", "script")
      %{"Record" => %{"Added" => "2005-10-16", "Description" => ["Arabic"],
        "Subtag" => "arab", "Type" => "script"}, "Subtag" => "arab"}

  """
  @spec find(map | String.t(), String.t()) :: map
  def find(tag, filter) when is_map(tag), do: Enum.find(subtags(tag), &(type(&1) == filter))
  def find(tag, filter) when is_binary(tag), do: tag |> new() |> find(filter)

  @doc """
  Returns `true` if the tag is valid, `false` otherwise.

  A tag is valid when every subtag is registered, appears in the order
  required by [RFC 5646 section 2.2.9](https://tools.ietf.org/html/rfc5646#section-2.2.9),
  and is not deprecated. See `errors/1` for why a tag was rejected.

  ## Examples

      iex> LangTags.Tag.valid?("en-GB")
      true
      iex> LangTags.Tag.valid?("en-en")
      false
      iex> LangTags.Tag.valid?("wubble")
      false

  """
  @spec valid?(map | String.t()) :: boolean
  def valid?(tag) when is_map(tag), do: errors(tag) == []
  def valid?(tag) when is_binary(tag), do: tag |> new() |> valid?()

  @doc """
  Returns every reason the tag is invalid, or an empty list if it is valid.

  Each entry is a map with a `:code`, the offending `:subtag`, and a
  human-readable `:message`. All problems are reported, not just the first,
  so a caller can show them together rather than one per attempt.

  Possible codes:

    * `:deprecated` - the tag itself is registered but deprecated
    * `:subtag_deprecated` - a subtag is deprecated
    * `:empty` - the tag is empty, or a leading, trailing, or doubled hyphen
      produces an empty subtag
    * `:invalid_character` - a subtag contains something other than ASCII
      letters and digits
    * `:no_language` - the tag does not begin with a language subtag
    * `:unknown` - a code is not in the registry
    * `:too_long` - an extension or private-use subtag exceeds 8 characters
    * `:empty_extension` - an extension singleton is not followed by a subtag
    * `:empty_private_use` - the private-use singleton `x` is not followed by
      a subtag
    * `:duplicate_extension` - the same extension singleton appears twice
    * `:extra_language`, `:extra_extlang`, `:extra_script`, `:extra_region` -
      a subtag type that may appear only once appears more than once
    * `:duplicate_variant` - the same variant subtag appears twice
    * `:wrong_order` - subtags are not in the order required by the ABNF
    * `:suppress_script` - the script subtag is the language's default and
      should be omitted

  ## Examples

      iex> LangTags.Tag.errors("en-GB")
      []

      iex> [error] = LangTags.Tag.errors("art-lojban")
      iex> error.code
      :deprecated

      iex> [error] = LangTags.Tag.errors("en-en")
      iex> {error.code, error.subtag}
      {:extra_language, "en"}

      iex> [error] = LangTags.Tag.errors("gsw-Latn")
      iex> error.message
      "the script subtag 'latn' is the default for language 'gsw' and should be omitted"

  """
  @spec errors(map | String.t()) :: [error]
  def errors(tag) when is_binary(tag), do: tag |> new() |> errors()

  def errors(tag) when is_map(tag) do
    # Grandfathered and redundant tags are registered as a whole, so they are
    # judged as a whole rather than decomposed into subtags.
    case tag["Record"] do
      nil ->
        subtag_errors(tag)

      %{"Deprecated" => date} ->
        [error(:deprecated, tag["Tag"], "the tag '#{tag["Tag"]}' is deprecated as of #{date}")]

      _registered ->
        []
    end
  end

  defp subtag_errors(tag) do
    subtags = String.split(tag["Tag"], "-")

    # A tag that is not well-formed at this level cannot be decomposed into
    # subtags of a known type, so these problems are reported on their own.
    with [] <- empty_errors(tag["Tag"]),
         [] <- character_errors(subtags) do
      decomposition_errors(subtags)
    end
  end

  # An empty tag, or a leading, trailing, or doubled hyphen, splits into empty
  # components that no subtag check would recognize, so they are rejected
  # before decomposition.
  defp empty_errors(""), do: [error(:empty, "", "the tag is empty")]

  defp empty_errors(tag) do
    if "" in String.split(tag, "-") do
      [error(:empty, "", "the tag contains an empty subtag")]
    else
      []
    end
  end

  # Subtags are made of ASCII letters and digits only (RFC 5646 section 2.1).
  # Without this check a stray character hides in whatever a subtag is taken
  # for: "é" has a length of one and would pass for a singleton.
  defp character_errors(subtags) do
    for subtag <- subtags, not alphanumeric?(subtag) do
      error(:invalid_character, subtag, "the subtag '#{subtag}' contains a character other than a letter or digit")
    end
  end

  defp alphanumeric?(<<char, rest::binary>>) when char in ?a..?z or char in ?0..?9, do: alphanumeric?(rest)
  defp alphanumeric?(<<>>), do: true
  defp alphanumeric?(_other), do: false

  defp decomposition_errors(subtags) do
    # Everything from the first singleton onwards is an extension or a
    # private-use sequence and is not classified as a subtag.
    {codes, rest} = Enum.split_while(subtags, &(String.length(&1) > 1))

    sequences = chunk_by_singleton(rest)
    classified = codes |> Enum.with_index() |> Enum.map(fn {code, i} -> classify(code, i) end)

    Enum.concat([
      sequence_errors(sequences),
      unknown_errors(classified),
      no_language_errors(classified, sequences),
      deprecated_subtag_errors(classified),
      extra_subtag_errors(classified),
      duplicate_variant_errors(classified),
      order_errors(classified),
      suppress_script_errors(classified)
    ])
  end

  defp classify(code, index) do
    available = Registry.types(code)

    %{
      code: code,
      type: Enum.find(candidate_types(index, String.length(code)), &(&1 in available)),
      known?: available != []
    }
  end

  # A language subtag may only appear at the front of a tag; anywhere else its
  # type would be indeterminate. These mirror the assumptions `subtags/1`
  # makes, so classification and validation agree.
  defp candidate_types(0, _length), do: ["language"]
  # Should be a region, but a misplaced language subtag is possible.
  defp candidate_types(_index, 2), do: ["region", "language"]
  # Could be a numeric region code, e.g. "001" for World.
  defp candidate_types(_index, 3), do: ["region", "extlang", "language"]
  # Could be a numeric variant.
  defp candidate_types(_index, 4), do: ["variant", "script"]
  defp candidate_types(_index, _length), do: ["variant"]

  # A sequence that repeats, as in "en-u-u", has the same problem each time,
  # which is reported once.
  defp sequence_errors(sequences) do
    content_errors = sequences |> Enum.flat_map(&sequence_content_errors/1) |> Enum.uniq()

    content_errors ++ duplicate_extension_errors(sequences)
  end

  defp sequence_content_errors({"x", []}) do
    [error(:empty_private_use, "x", "the private-use singleton 'x' is not followed by a subtag")]
  end

  defp sequence_content_errors({"x", subtags}), do: too_long_errors(subtags, "private-use")

  defp sequence_content_errors({singleton, []}) do
    [error(:empty_extension, singleton, "the extension '#{singleton}' is not followed by a subtag")]
  end

  defp sequence_content_errors({_singleton, subtags}), do: too_long_errors(subtags, "extension")

  # The limit applies to each component, not to the sequence as a whole, so
  # "en-x-more-than-eight-chars" is fine but "en-x-morethaneightchars" is not.
  defp too_long_errors(subtags, kind) do
    for subtag <- subtags, String.length(subtag) > 8 do
      error(:too_long, subtag, "the #{kind} subtag '#{subtag}' is longer than 8 characters")
    end
  end

  # A singleton may introduce only one extension (RFC 5646 section 2.2.9).
  # 'x' cannot repeat: everything after it belongs to the private-use sequence.
  defp duplicate_extension_errors(sequences) do
    sequences
    |> Enum.frequencies_by(fn {singleton, _subtags} -> singleton end)
    |> Enum.filter(fn {_singleton, count} -> count > 1 end)
    |> Enum.sort()
    |> Enum.map(fn {singleton, _count} ->
      error(:duplicate_extension, singleton, "the extension '#{singleton}' appears more than once")
    end)
  end

  defp unknown_errors(classified) do
    for %{known?: false, code: code} <- classified do
      error(:unknown, code, "'#{code}' is not registered")
    end
  end

  # A tag made up only of a private-use sequence, such as "x-local", has no
  # language subtag and does not need one. An extension has to follow one.
  defp no_language_errors([], [{"x", _subtags} | _rest]), do: []
  defp no_language_errors([], [{singleton, _subtags} | _rest]), do: [no_language_error(singleton)]
  defp no_language_errors([%{type: "language"} | _rest], _sequences), do: []
  defp no_language_errors([%{code: code} | _rest], _sequences), do: [no_language_error(code)]

  defp no_language_error(code) do
    error(:no_language, code, "the tag does not begin with a language subtag")
  end

  defp deprecated_subtag_errors(classified) do
    for %{type: type, code: code} when not is_nil(type) <- classified,
        date = Registry.subtag(code, type)["Deprecated"] do
      error(:subtag_deprecated, code, "the #{type} subtag '#{code}' is deprecated as of #{date}")
    end
  end

  defp extra_subtag_errors(classified) do
    Enum.flat_map(@singular_types, fn {type, code} ->
      classified
      |> Enum.filter(&(&1.type == type))
      |> extras_after_first(type, code)
    end)
  end

  defp extras_after_first([_first, _second | _rest] = found, type, code) do
    for %{code: subtag} <- tl(found) do
      error(code, subtag, "extra #{type} subtag '#{subtag}' found")
    end
  end

  defp extras_after_first(_none_or_one, _type, _code), do: []

  defp duplicate_variant_errors(classified) do
    classified
    |> Enum.filter(&(&1.type == "variant"))
    |> Enum.frequencies_by(& &1.code)
    |> Enum.filter(fn {_code, count} -> count > 1 end)
    |> Enum.sort()
    |> Enum.map(fn {code, _count} ->
      error(:duplicate_variant, code, "duplicate variant subtag '#{code}' found")
    end)
  end

  defp order_errors(classified) do
    classified
    |> Enum.filter(& &1.type)
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.filter(fn [before, subtag] -> @ranks[before.type] > @ranks[subtag.type] end)
    |> Enum.map(fn [_before, subtag] ->
      error(
        :wrong_order,
        subtag.code,
        "the #{subtag.type} subtag '#{subtag.code}' is out of order"
      )
    end)
  end

  # A script subtag that merely restates the language's default adds nothing.
  # See RFC 5646 section 3.1.9.
  defp suppress_script_errors(classified) do
    with %{code: language} <- Enum.find(classified, &(&1.type == "language")),
         suppress when is_binary(suppress) <-
           Registry.subtag(language, "language")["Suppress-Script"],
         script = String.downcase(suppress),
         %{code: ^script} <- Enum.find(classified, &(&1.type == "script" and &1.code == script)) do
      [
        error(
          :suppress_script,
          script,
          "the script subtag '#{script}' is the default for language '#{language}' and should be omitted"
        )
      ]
    else
      _no_redundant_script -> []
    end
  end

  defp error(code, subtag, message) do
    %{code: code, subtag: subtag, message: message}
  end

  @doc """
  Returns "grandfathered" if the tag is grandfathered, "redundant" if the tag is redundant, and "tag" if neither.

  For a definition of grandfathered and redundant tags, see [RFC 5646 section 2.2.8](http://tools.ietf.org/html/rfc5646#section-2.2.8).

  ## Examples

      iex> LangTags.Tag.type("art-lojban")
      "grandfathered"
      iex> LangTags.Tag.type("az-Arab")
      "redundant"

  """
  @spec type(map | String.t()) :: String.t()
  def type(tag) when is_map(tag), do: tag["Record"]["Type"] || "tag"
  def type(tag) when is_binary(tag), do: tag |> new() |> type()

  @doc """
  Returns `true` if the tag is grandfathered, otherwise returns `false`

  ## Examples

      iex> LangTags.Tag.grandfathered?("zh-xiang")
      true
      iex> LangTags.Tag.grandfathered?("az-Arab")
      false

  """
  @spec grandfathered?(String.t()) :: boolean
  def grandfathered?(tag), do: Registry.grandfathered?(tag)

  @doc """
  Returns `true` if the tag is redundant, otherwise returns `false`

  ## Examples

      iex> LangTags.Tag.redundant?("az-Arab")
      true
      iex> LangTags.Tag.redundant?("zh-xiang")
      false

  """
  @spec redundant?(String.t()) :: boolean
  def redundant?(tag), do: Registry.redundant?(tag)

  @doc """
  For grandfathered or redundant tags, returns a date string reflecting the date the tag was added to the registry.

  ## Examples

      iex> LangTags.Tag.added("cel-gaulish")
      "2001-05-25"

  """
  @spec added(map | String.t()) :: String.t() | nil
  def added(tag) when is_map(tag), do: tag["Record"]["Added"]
  def added(tag) when is_binary(tag), do: tag |> new() |> added()

  @doc """
  For grandfathered or redundant tags, returns a date string reflecting the deprecation date if the tag is deprecated.

  ## Examples

      iex> LangTags.Tag.deprecated("art-lojban")
      "2003-09-02"
      iex> "zh-cmn-Hant" |> LangTags.Tag.new() |> LangTags.Tag.deprecated()
      "2009-07-29"

  """
  @spec deprecated(map | String.t()) :: String.t() | nil
  def deprecated(tag) when is_map(tag), do: tag["Record"]["Deprecated"]
  def deprecated(tag) when is_binary(tag), do: tag |> new() |> deprecated()

  @doc """
  Returns a list of tag descriptions for grandfathered or redundant tags, otherwise returns an empty list.

  ## Examples

      iex> LangTags.Tag.descriptions("art-lojban")
      ["Lojban"]

  """
  @spec descriptions(map | String.t()) :: String.t() | []
  def descriptions(tag) when is_map(tag), do: tag["Record"]["Description"] || []
  def descriptions(tag) when is_binary(tag), do: tag |> new() |> descriptions()

  @doc """
  Format a tag according to the case conventions defined in [RFC 5646 section 2.1.1](http://tools.ietf.org/html/rfc5646#section-2.1.1).

  ## Examples

      iex> LangTags.Tag.format("en-gb-oed")
      "en-GB-oed"
      iex> "en-gb" |> LangTags.Tag.new() |> LangTags.Tag.format()
      "en-GB"

  """
  @spec format(map | String.t()) :: String.t()
  def format(tag) when is_binary(tag), do: tag |> new() |> format()

  def format(tag) when is_map(tag) do
    # The conventions apply only up to the first singleton. Everything from
    # there on is an extension or private-use sequence and stays lowercase,
    # which `new/1` has already made it.
    {subtags, from_singleton} =
      tag["Tag"] |> String.split("-") |> Enum.split_while(&(String.length(&1) > 1))

    Enum.join(format_subtags(subtags) ++ from_singleton, "-")
  end

  ## Helpers
  defp process_subtags(_tag, "grandfathered"), do: []

  defp process_subtags(tag, _) do
    codes = tag["Tag"] |> String.split("-") |> Enum.with_index()

    subtags =
      Enum.reduce_while(codes, [], fn {code, index}, subtags ->
        # Singletons and anything after are unhandled.
        if String.length(code) < 2 do
          # Stop the loop (stop processing after a singleton).
          {:halt, subtags}
        else
          subtags = process_subtag_by_index(index, code, subtags)
          {:cont, subtags}
        end
      end)

    Enum.reverse(subtags)
  end

  # Grandfathered tags are registered whole, so a leading singleton such as the
  # "i" of "i-klingon" introduces nothing and must not be read as a sequence.
  defp process_extensions(_tag, "grandfathered"), do: %{}

  defp process_extensions(tag, _) do
    tag
    |> singleton_sequences()
    |> Enum.reject(fn {singleton, _subtags} -> singleton == "x" end)
    |> Map.new()
  end

  defp process_private_use(_tag, "grandfathered"), do: []

  defp process_private_use(tag, _) do
    case tag |> singleton_sequences() |> List.keyfind("x", 0) do
      {"x", subtags} -> subtags
      nil -> []
    end
  end

  # Everything up to the first singleton is a registered subtag and belongs to
  # `subtags/1`; from there on the tag is a series of singleton-led sequences.
  defp singleton_sequences(tag) do
    tag["Tag"]
    |> String.split("-")
    |> Enum.drop_while(&(String.length(&1) > 1))
    |> chunk_by_singleton()
  end

  defp chunk_by_singleton([]), do: []

  # Private-use subtags may be a single character, so once 'x' appears nothing
  # after it opens another sequence.
  defp chunk_by_singleton(["x" | rest]), do: [{"x", rest}]

  defp chunk_by_singleton([singleton | rest]) do
    {subtags, remainder} = Enum.split_while(rest, &(String.length(&1) > 1))
    [{singleton, subtags} | chunk_by_singleton(remainder)]
  end

  # The first subtag is the language and is never recased.
  defp format_subtags([]), do: []
  defp format_subtags([language | rest]), do: [language | Enum.map(rest, &format_subtag/1)]

  defp format_subtag(subtag) do
    case String.length(subtag) do
      2 -> String.upcase(subtag)
      4 -> String.capitalize(subtag)
      _ -> subtag
    end
  end

  ## Process subtags
  defp process_subtag_by_index(0, code, subtags) do
    # Language subtags may only appear at the beginning of the tag, otherwise the subtag type is indeterminate.
    if subtag = SubTag.find(code, "language"), do: [subtag | subtags], else: subtags
  end

  defp process_subtag_by_index(_, code, subtags) do
    code |> String.length() |> process_subtag_by_string_length(code, subtags)
  end

  defp process_subtag_by_string_length(2, code, subtags) do
    # Should be a region, but, in case of error we can assume
    # a language type in the wrong place
    types = ["region", "language"]
    find_subtag(code, subtags, types)
  end

  defp process_subtag_by_string_length(3, code, subtags) do
    # Could be a numeric region code e.g. '001' for 'World'
    # As a second case we try with "extlang"
    # Error case: language subtag in the wrong place.
    types = ["region", "extlang", "language"]
    find_subtag(code, subtags, types)
  end

  defp process_subtag_by_string_length(4, code, subtags) do
    # Could be a numeric variant.
    types = ["variant", "script"]
    find_subtag(code, subtags, types)
  end

  defp process_subtag_by_string_length(_, code, subtags) do
    # Should be a variant
    find_subtag(code, subtags, ["variant"])
  end

  defp find_subtag(code, subtags, types) do
    Enum.reduce_while(types, subtags, fn type, acc ->
      if subtag = SubTag.find(code, type) do
        {:halt, [subtag | acc]}
      else
        {:cont, acc}
      end
    end)
  end
end
