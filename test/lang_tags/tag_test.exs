defmodule LangTags.TagTest do
  use ExUnit.Case, async: true

  import LangTags.Tag,
    only: [
      added: 1,
      deprecated: 1,
      descriptions: 1,
      format: 1,
      language: 1,
      new: 1,
      preferred: 1,
      region: 1,
      subtags: 1,
      type: 1,
      valid?: 1
    ]

  alias LangTags.SubTag, as: ST
  alias LangTags.Tag

  doctest Tag

  test "extensions/1 groups each singleton with the subtags that follow it" do
    assert Tag.extensions("en-u-ca-buddhist-t-en") == %{"u" => ["ca", "buddhist"], "t" => ["en"]}
  end

  test "extensions/1 returns an empty map for a tag without extensions" do
    assert Tag.extensions("en-US") == %{}
  end

  test "extensions/1 excludes the private-use sequence" do
    # 'x' introduces private use, not an extension. See RFC 5646 section 2.2.7.
    assert Tag.extensions("en-u-ca-buddhist-x-priv") == %{"u" => ["ca", "buddhist"]}
    assert Tag.extensions("en-x-priv") == %{}
  end

  test "extensions/1 returns an empty map for grandfathered tags" do
    # 'i-klingon' opens with a singleton, but it is registered whole and so has
    # no extension sequence to report.
    assert Tag.extensions("i-klingon") == %{}
  end

  test "extensions/1 accepts a tag map as well as a string" do
    assert "en-u-ca-buddhist" |> new() |> Tag.extensions() == %{"u" => ["ca", "buddhist"]}
  end

  test "private_use/1 returns the subtags following the 'x' singleton" do
    assert Tag.private_use("en-x-priv-more") == ["priv", "more"]
  end

  test "private_use/1 returns an empty list when the tag has no private-use sequence" do
    assert Tag.private_use("en-US") == []
    assert Tag.private_use("en-u-ca-buddhist") == []
  end

  test "private_use/1 reads a tag that is wholly private use" do
    assert Tag.private_use("x-local") == ["local"]
  end

  test "private_use/1 returns an empty list for grandfathered tags" do
    assert Tag.private_use("i-klingon") == []
  end

  test "private_use/1 lowercases the sequence and accepts a tag map" do
    assert Tag.private_use("en-X-Priv") == ["priv"]
    assert "en-x-priv" |> new() |> Tag.private_use() == ["priv"]
  end

  test "type/1 returns 'grandfathered'" do
    # Classified as grandfathered in the registry.
    assert "en-GB-oed" |> new() |> type() == "grandfathered"
  end

  test "type/1 returns 'redundant'" do
    # Classified as redundant in the registry.
    assert "az-Arab" |> new() |> type() == "redundant"
    assert "uz-Cyrl" |> new() |> type() == "redundant"
    assert "zh-cmn-Hant" |> new() |> type() == "redundant"
  end

  test "type/1 returns 'tag'" do
    # Maltese (mt) is a subtag but valid as a standalone tag.
    assert "mt" |> new() |> type() == "tag"
  end

  test "subtags/1 returns subtags with correct type" do
    subtags = "en" |> new() |> subtags()
    assert Enum.count(subtags) == 1
    assert subtags |> List.first() |> ST.type() == "language"
    assert subtags |> List.first() |> ST.format() == "en"

    # Lowercase - lookup should be case insensitive.
    subtags = "en-mt" |> new() |> subtags()
    assert Enum.count(subtags) == 2
    assert subtags |> List.first() |> ST.type() == "language"
    assert subtags |> List.first() |> ST.format() == "en"
    assert subtags |> Enum.at(1) |> ST.type() == "region"
    assert subtags |> Enum.at(1) |> ST.format() == "MT"

    subtags = "en-mt-arab" |> new() |> subtags()
    assert Enum.count(subtags) == 3
    assert subtags |> Enum.at(0) |> ST.type() == "language"
    assert subtags |> Enum.at(0) |> ST.format() == "en"
    assert subtags |> Enum.at(1) |> ST.type() == "region"
    assert subtags |> Enum.at(1) |> ST.format() == "MT"
    assert subtags |> Enum.at(2) |> ST.type() == "script"
    assert subtags |> Enum.at(2) |> ST.format() == "Arab"
  end

  test "subtags/1 returns only existent subtags" do
    assert "hello" |> new() |> subtags() == []

    subtags = "en-hello" |> new() |> subtags()
    assert Enum.count(subtags) == 1
    assert subtags |> List.first() |> ST.type() == "language"
    assert subtags |> List.first() |> ST.format() == "en"
  end

  test "subtags/1 handles private tags" do
    subtags = "en-GB-x-Beano" |> new() |> subtags()
    assert Enum.count(subtags) == 2
    assert subtags |> List.first() |> ST.type() == "language"
    assert subtags |> List.first() |> ST.format() == "en"
    assert subtags |> List.last() |> ST.type() == "region"
    assert subtags |> List.last() |> ST.format() == "GB"
  end

  test "subtags/1 returns empty array for grandfathered tag" do
    tag = new("en-GB-oed")
    assert type(tag) == "grandfathered"
    subtags = subtags(tag)
    assert subtags == []
    assert region(tag) == nil
    assert language(tag) == nil
  end

  test "subtags/1 returns array for redundant tag" do
    tag = new("az-Arab")
    assert type(tag) == "redundant"
    subtags = subtags(tag)
    assert Enum.count(subtags) == 2
    assert subtags |> List.first() |> ST.format() == "az"
    assert subtags |> List.last() |> ST.format() == "Arab"
  end

  test "valid?/1 returns true for valid tag" do
    assert "en" |> new() |> valid?()
    assert "en-GB" |> new() |> valid?()
    assert "gsw" |> new() |> valid?()
    assert "de-CH" |> new() |> valid?()
  end

  test "valid?/1 returns true for subtag followed by private tag" do
    assert "en-x-whatever" |> new() |> valid?()
  end

  test "valid?/1 returns true for non-deprecated grandfathered tag" do
    # Grandfathered but not deprecated, therefore valid.
    tag = new("i-default")
    assert type(tag) == "grandfathered"
    refute deprecated(tag)
    assert valid?(tag)
  end

  test "valid?/1 returns true for non-deprecated redundant tag" do
    # Redundant but not deprecated, therefore valid.
    tag = new("zh-Hans")
    assert type(tag) == "redundant"
    refute deprecated(tag)
    assert valid?(tag)

    tag = new("es-419")
    assert type(tag) == "redundant"
    refute deprecated(tag)
    assert valid?(tag)
  end

  test "valid?/1 returns true for subtags inside a private-use range" do
    # qaa..qtz, Qaaa..Qabx, QM..QZ and XA..XZ are each registered as a range.
    for tag <- ~w(qaa qtz en-Qaaa en-Qabx en-QM en-XA ar-XB qab-Qaaa-XZ) do
      assert valid?(tag), "expected #{tag} to be valid"
    end
  end

  test "valid?/1 returns false for subtags just outside a private-use range" do
    for tag <- ~w(en-Qaby en-Qqqq en-QL) do
      refute valid?(tag), "expected #{tag} to be invalid"
    end
  end

  test "valid?/1 returns false for non-existent tag" do
    refute "zzz" |> new() |> valid?()
    refute "zzz-Latn" |> new() |> valid?()
    refute "en-Lzzz" |> new() |> valid?()
  end

  test "valid?/1 returns false for deprecated grandfathered tag" do
    # Grandfathered and deprecated, therefore invalid.
    tag = new("art-lojban")
    assert type(tag) == "grandfathered"
    assert deprecated(tag)
    refute valid?(tag)
  end

  test "valid?/1 returns false for deprecated redundant tag" do
    # Redundant and deprecated, therefore invalid.
    tag = new("zh-cmn")
    assert type(tag) == "redundant"
    assert deprecated(tag)
    refute valid?(tag)
    tag = new("zh-cmn-Hans")
    assert type(tag) == "redundant"
    assert deprecated(tag)
    refute valid?(tag)
  end

  test "valid?/1 returns false if contains deprecated subtags" do
    # Moldovan (mo) is deprecated as a language.
    refute "mo" |> new() |> valid?()

    # Neutral Zone (NT) is deprecated as a region.
    refute "en-NT" |> new() |> valid?()
  end

  test "valid?/1 returns false for tag with redundant script subtag" do
    # Swiss German (gsw) has a suppress script of Latn.
    refute "gsw-Latn" |> new() |> valid?()
  end

  test "valid?/1 returns false if tag contains no language tag and is not grandfathered or redundant" do
    refute "IQ-Arab" |> new() |> valid?()
    refute "419" |> new() |> valid?()
  end

  test "valid?/1 returns false for an empty tag" do
    refute "" |> new() |> valid?()
    refute "   " |> new() |> valid?()
  end

  test "valid?/1 returns false if the tag contains an empty subtag" do
    refute "-en" |> new() |> valid?()
    refute "en-" |> new() |> valid?()
    refute "en--US" |> new() |> valid?()
  end

  test "errors/1 reports an empty tag" do
    assert [%{code: :empty, message: "the tag is empty"}] = Tag.errors("")
  end

  test "errors/1 reports empty subtags" do
    for tag <- ["-en", "en-", "en--US"] do
      assert [%{code: :empty}] = Tag.errors(tag)
    end
  end

  describe "errors/1 on tags that are not well-formed" do
    test "reports a subtag containing anything other than letters and digits" do
      assert [%{code: :invalid_character, subtag: "en_us"}] = Tag.errors("en_US")
      assert [%{code: :invalid_character, subtag: "en us"}] = Tag.errors("en US")
      assert [%{code: :invalid_character, subtag: "é"}] = Tag.errors("é")
      assert [%{code: :invalid_character, subtag: "!!!"}] = Tag.errors("en-x-!!!")
      assert [%{code: :invalid_character, subtag: "c@"}] = Tag.errors("en-u-c@")
      # KELVIN SIGN lowercases to an ASCII "k", but it is not a letter a
      # subtag may contain.
      assert [%{code: :invalid_character}] = Tag.errors("en-\u212AR")
      assert [%{code: :invalid_character}] = Tag.errors("\u212Ao")
      refute valid?("en-\u212AR")
    end

    test "reports the written form of a private-use range, which is not itself a subtag" do
      assert [%{code: :invalid_character, subtag: "qaa..qtz"}] = Tag.errors("qaa..qtz")
    end

    test "reports an extension that is not followed by a subtag" do
      assert [%{code: :empty_extension, subtag: "u"}] = Tag.errors("en-u")
      assert [%{code: :empty_extension, subtag: "u"}] = Tag.errors("en-u-x-priv")
      # An extension subtag has at least two characters, so 'b' opens a second
      # extension and leaves 'a' without one.
      assert [%{code: :empty_extension, subtag: "a"}] = Tag.errors("en-a-b-ccc")
    end

    test "reports a private-use singleton that is not followed by a subtag" do
      for tag <- ~w(x en-x en-GB-x en-u-ca-x) do
        assert [%{code: :empty_private_use, subtag: "x"}] = Tag.errors(tag)
      end
    end

    test "reports an extension singleton that appears more than once" do
      # RFC 5646 section 2.2.9 makes this a condition of validity.
      assert [%{code: :duplicate_extension, subtag: "a"}] = Tag.errors("en-a-bbb-a-ccc")
      assert [%{code: :duplicate_extension, subtag: "u"}] = Tag.errors("en-u-ca-u-nu")
      # Each problem is reported once, however often the singleton repeats.
      assert [%{code: :empty_extension, subtag: "u"}, %{code: :duplicate_extension, subtag: "u"}] =
               Tag.errors("sgn-u-u")
    end

    test "reports a tag that opens with an extension instead of a language" do
      assert [%{code: :no_language, subtag: "a"}] = Tag.errors("a-bbb")
      assert [%{code: :no_language, subtag: "u"}] = Tag.errors("u-ca-buddhist")
    end

    test "says whether an overlong subtag sits in an extension or in private use" do
      assert [%{code: :too_long, message: message}] = Tag.errors("en-u-toolongsubtag")
      assert message == "the extension subtag 'toolongsubtag' is longer than 8 characters"

      assert [%{code: :too_long, message: message}] = Tag.errors("en-x-toolongsubtag")
      assert message == "the private-use subtag 'toolongsubtag' is longer than 8 characters"
    end

    test "accepts anything alphanumeric of up to 8 characters after 'x'" do
      # Private-use subtags may be a single character, so nothing after 'x'
      # opens an extension or counts as a repeated singleton.
      for tag <- ~w(x-local x-a en-x-a-b en-x-a-bbb-a-ccc en-u-ca-buddhist-x-u-ca) do
        assert Tag.errors(tag) == [], "expected #{tag} to be valid"
      end
    end
  end

  test "private_use/1 keeps single-character subtags" do
    assert Tag.private_use("en-x-a-b") == ["a", "b"]
  end

  test "extensions/1 reads nothing after 'x' as an extension" do
    assert Tag.extensions("en-x-a-b") == %{}
    assert Tag.extensions("en-u-ca-x-t-en") == %{"u" => ["ca"]}
  end

  test "valid?/1 returns false if language subtag is not front of tag" do
    refute "GB-en" |> new() |> valid?()
  end

  test "valid?/1 returns false if more than one language subtag appears" do
    refute "en-en" |> new() |> valid?()
    refute "ko-en" |> new() |> valid?()
  end

  test "valid?/1 returns false if more than one region subtag appears" do
    refute "en-001-gb" |> new() |> valid?()
    refute "gb-001" |> new() |> valid?()
  end

  test "valid?/1 returns false if more than one extlang subtag appears" do
    refute "en-asp-bog" |> new() |> valid?()
  end

  test "valid?/1 returns false if more than one script subtag appears" do
    refute "arb-Latn-Cyrl" |> new() |> valid?()
  end

  test "valid?/1 returns false if a duplicate variant subtag appears" do
    refute "ca-valencia-valencia" |> new() |> valid?()
  end

  test "valid?/1 returns false if private-use subtag contains more than 8 characters" do
    # i.e. more than 8 in each component, not in total.

    # Long in total, but every component is within the limit.
    assert "en-x-more-than-eight-chars" |> new() |> valid?()

    # A single component of 18 characters.
    refute "en-x-morethaneightchars" |> new() |> valid?()
  end

  test "valid?/1 returns false if script subtag is same as language suppress-script" do
    refute "en-Latn" |> new() |> valid?()
    refute "en-GB-Latn" |> new() |> valid?()
    refute "gsw-Latn" |> new() |> valid?()
  end

  test "deprecated/1 returns deprecation date when available" do
    # Redundant and deprecated.
    tag = new("zh-cmn-Hant")
    assert type(tag) == "redundant"
    assert deprecated(tag) == "2009-07-29"

    # Redundant but not deprecated.
    tag = new("zh-Hans")
    assert type(tag) == "redundant"
    refute deprecated(tag)

    # Grandfathered and deprecated.
    tag = new("zh-xiang")
    assert type(tag) == "grandfathered"
    assert deprecated(tag) == "2009-07-29"

    # Grandfathered but not deprecated.
    tag = new("i-default")
    assert type(tag) == "grandfathered"
    refute deprecated(tag)
  end

  test "added/1 returns add date when available" do
    # Redundant and deprecated.
    tag = new("zh-cmn-Hant")
    assert type(tag) == "redundant"
    assert added(tag) == "2005-07-15"

    # Redundant but not deprecated.
    tag = new("zh-Hans")
    assert type(tag) == "redundant"
    refute deprecated(tag)
    assert added(tag) == "2003-05-30"

    # Grandfathered and deprecated.
    tag = new("zh-xiang")
    assert type(tag) == "grandfathered"
    assert added(tag) == "1999-12-18"

    # Grandfathered but not deprecated.
    tag = new("i-default")
    assert type(tag) == "grandfathered"
    refute deprecated(tag)
    assert added(tag) == "1998-03-10"
  end

  test "descriptions/1 returns descriptions when available" do
    tag = new("i-default")
    assert type(tag) == "grandfathered"
    refute deprecated(tag)
    assert descriptions(tag) == ["Default Language"]

    # Otherwise returns an empty array.
    assert "en" |> new() |> descriptions() == []
  end

  test "format/1 formats tag according to conventions" do
    assert "en" |> new() |> format() == "en"
    assert "En" |> new() |> format() == "en"
    assert "EN" |> new() |> format() == "en"
    assert "eN" |> new() |> format() == "en"
    assert "en-gb" |> new() |> format() == "en-GB"
    assert "en-gb-oed" |> new() |> format() == "en-GB-oed"
    assert "az-latn" |> new() |> format() == "az-Latn"
    assert "ZH-hant-hK" |> new() |> format() == "zh-Hant-HK"
  end

  test "format/1 leaves every subtag after a singleton in lowercase" do
    # RFC 5646 section 2.1.1 exempts two- and four-letter subtags from being
    # upper- or title-cased once a singleton has appeared, however far back.
    assert format("en-u-ca-buddhist-nu-thai") == "en-u-ca-buddhist-nu-thai"
    assert format("EN-us-U-CA-gregory-NU-latn") == "en-US-u-ca-gregory-nu-latn"
    assert format("de-t-en-us-m0-ungegn") == "de-t-en-us-m0-ungegn"
    assert format("az-latn-x-latn") == "az-Latn-x-latn"
    assert format("en-x-us-latn") == "en-x-us-latn"
  end

  test "preferred/1 returns preferred tag if available" do
    tag = new("zh-cmn-Hant")

    assert type(tag) == "redundant"
    assert deprecated(tag)
    assert preferred(tag)
    assert tag |> preferred() |> format() == "cmn-Hant"

    refute "zh-Hans" |> new() |> preferred()
  end

  describe "canonicalize/1" do
    defp canonical(tag), do: tag |> Tag.canonicalize() |> format()

    test "replaces a deprecated language subtag with its preferred value" do
      assert canonical("iw-IL") == "he-IL"
      assert canonical("in") == "id"
      assert canonical("mo-MD") == "ro-MD"
    end

    test "replaces a deprecated region subtag with its preferred value" do
      assert canonical("en-BU") == "en-MM"
      assert canonical("de-DD") == "de-DE"
    end

    test "replaces a language and its extlang with the extlang's preferred language" do
      assert canonical("zh-yue-HK") == "yue-HK"
      assert canonical("zh-cmn-Hant-TW") == "cmn-Hant-TW"
      assert canonical("sgn-ase") == "ase"
    end

    test "leaves an extlang alone under a language that is not its prefix" do
      assert canonical("en-yue") == "en-yue"
    end

    test "leaves a tag with more than one extlang alone" do
      # Only one extlang is allowed. Collapsing the first would leave the
      # second looking like the only one, and hide the error.
      for tag <- ~w(zh-yue-cmn zh-cmn-yue zh-yue-yue) do
        assert canonical(tag) == tag
        assert [%{code: :extra_extlang}] = Tag.errors(Tag.canonicalize(tag))
      end
    end

    test "replaces the tag that replacing a subtag produces" do
      # Replacing the region gives "sgn-DE" and "sgn-FR", which are deprecated
      # redundant tags with preferred values of their own.
      assert canonical("sgn-DD") == "gsg"
      assert canonical("sgn-FX") == "fsl"
    end

    test "replaces a deprecated redundant tag with its preferred value" do
      assert canonical("zh-cmn-Hant") == "cmn-Hant"
      assert canonical("sgn-BE-FR") == "sfb"
    end

    test "replaces a deprecated grandfathered tag with its preferred value" do
      assert canonical("i-klingon") == "tlh"
      assert canonical("art-lojban") == "jbo"
      assert canonical("en-GB-oed") == "en-GB-oxendict"
    end

    test "leaves a grandfathered tag that has no preferred value" do
      assert canonical("i-default") == "i-default"
    end

    test "canonicalizes the subtags of a redundant tag that has no preferred value" do
      assert canonical("az-Arab") == "az-Arab"
    end

    test "replaces a deprecated variant together with the variant its prefix names" do
      # The registry gives 'heploc' the prefix ja-Latn-hepburn and notes that
      # the preferred tag is ja-Latn-alalc97.
      assert canonical("ja-Latn-hepburn-heploc") == "ja-Latn-alalc97"
      assert canonical("ja-Latn-JP-hepburn-heploc") == "ja-Latn-JP-alalc97"
    end

    test "keeps the variant a prefix names when the tag is not under that prefix" do
      assert canonical("en-hepburn-heploc") == "en-hepburn-alalc97"
      assert canonical("ja-hepburn-heploc") == "ja-hepburn-alalc97"
      assert canonical("ja-Latn-heploc") == "ja-Latn-alalc97"
    end

    test "does not repeat a variant that is already there" do
      assert canonical("ja-Latn-heploc-alalc97") == "ja-Latn-alalc97"
      assert canonical("ja-Latn-alalc97-heploc") == "ja-Latn-alalc97"
      assert canonical("ja-Latn-hepburn-heploc-alalc97") == "ja-Latn-alalc97"
    end

    test "keeps a variant that was already repeated" do
      assert canonical("ja-Latn-alalc97-alalc97") == "ja-Latn-alalc97-alalc97"
    end

    test "replaces several deprecated subtags at once" do
      assert canonical("iw-BU") == "he-MM"
    end

    test "orders extensions by singleton and keeps private use last" do
      assert canonical("en-u-ca-buddhist-t-fr-x-b-a") == "en-t-fr-u-ca-buddhist-x-b-a"
      assert canonical("en-b-ccc-a-aaa") == "en-a-aaa-b-ccc"
    end

    test "leaves a tag that is already canonical" do
      for tag <- ~w(en en-GB zh-Hant-TW de-CH-1996 en-US-u-ca-gregory x-local qaa-Qaaa-XA) do
        assert canonical(tag) == tag
      end
    end

    test "keeps a deprecated subtag that has no preferred value" do
      # Neutral Zone (NT) was withdrawn without a replacement.
      assert canonical("en-NT") == "en-NT"
    end

    test "keeps subtags that are not registered" do
      assert canonical("iw-Qqqq-wubble") == "he-Qqqq-wubble"
      assert canonical("wubble") == "wubble"
    end

    test "keeps a script that restates the language's default" do
      # Dropping it is recommended elsewhere in the RFC, but is not part of
      # canonicalization.
      assert canonical("en-Latn") == "en-Latn"
    end

    test "returns a tag that cannot be split into subtags as it was given" do
      assert Tag.canonicalize("") == new("")
      assert Tag.canonicalize("en--US") == new("en--US")
      assert Tag.canonicalize("iw--IL") == new("iw--IL")
      assert Tag.canonicalize("en_US") == new("en_US")
      assert Tag.canonicalize("iw-é") == new("iw-é")
      assert Tag.canonicalize("iw-IL-x-!!!") == new("iw-IL-x-!!!")
    end

    test "still replaces subtags when an extension or private-use sequence is empty" do
      assert canonical("iw-IL-x") == "he-IL-x"
      assert canonical("iw-u") == "he-u"
    end

    test "returns a tag map, and accepts one" do
      assert Tag.canonicalize("IW-il") == %{"Tag" => "he-il"}
      assert "iw-IL" |> new() |> Tag.canonicalize() == new("he-IL")
    end

    test "carries the record of a result that is itself registered" do
      assert "zh-cmn-Hans" |> Tag.canonicalize() |> type() == "tag"
      assert Tag.canonicalize("iw-Hebr") == new("he-Hebr")
    end

    test "is idempotent" do
      for tag <- ~w(iw-IL zh-yue-HK zh-cmn-Hant i-klingon ja-Latn-hepburn-heploc en-u-ca-t-fr en-GB-oed sgn-DD) do
        once = Tag.canonicalize(tag)
        assert Tag.canonicalize(once) == once
      end
    end

    # Every registered tag, every region under every language that opens a
    # registered tag, and the extlang and variant shapes that have their own
    # rules. Deprecation is the only thing canonicalization may repair.
    defp canonicalize_corpus do
      tags = LangTags.Registry.tag_keys()
      regions = for {code, "region"} <- LangTags.Registry.subtag_keys(), not String.contains?(code, ".."), do: code
      languages = Enum.uniq(~w(en iw in ja ar ms) ++ Enum.map(tags, &(&1 |> String.split("-") |> hd())))
      extlangs = ~w(yue cmn ase ajp msi)
      variants = ~w(hepburn heploc alalc97)

      Enum.concat([
        tags,
        for(language <- languages, region <- regions, do: "#{language}-#{region}"),
        for(language <- ~w(zh en sgn ar ms), a <- extlangs, do: "#{language}-#{a}"),
        for(language <- ~w(zh en sgn ar ms), a <- extlangs, b <- extlangs, do: "#{language}-#{a}-#{b}"),
        for(
          prefix <- ~w(ja ja-latn ja-latn-jp en en-latn),
          a <- variants,
          b <- [nil | variants],
          c <- [nil | variants],
          do: Enum.join([prefix, a | Enum.reject([b, c], &is_nil/1)], "-")
        )
      ])
    end

    defp error_codes(tag), do: tag |> Tag.errors() |> Enum.map(& &1.code) |> Enum.uniq()

    test "is idempotent across the registry" do
      for tag <- canonicalize_corpus() do
        once = Tag.canonicalize(tag)
        assert Tag.canonicalize(once) == once, "canonicalizing #{tag} twice gave a different tag than once"
      end
    end

    test "neither hides nor adds an error other than a deprecation" do
      deprecations = [:deprecated, :subtag_deprecated]

      for tag <- canonicalize_corpus() do
        before = error_codes(tag) -- deprecations
        canonical = Tag.canonicalize(tag)

        assert error_codes(canonical) -- deprecations == before,
               "#{tag} became #{canonical["Tag"]} and its errors changed from #{inspect(before)}"
      end
    end

    test "turns a tag that is only invalid for being deprecated into a valid one" do
      for tag <- ~w(iw-IL in zh-cmn-Hant zh-yue i-klingon en-BU) do
        refute valid?(tag)
        assert tag |> Tag.canonicalize() |> valid?(), "expected the canonical form of #{tag} to be valid"
      end
    end
  end

  test "region/1 and language/1 return subtags for redundant tags" do
    tag = new("es-419")
    assert tag |> region() |> descriptions() == ["Latin America and the Caribbean"]
    assert tag |> language() |> descriptions() == ["Spanish", "Castilian"]

    tag = new("sgn-NL")
    assert tag |> region() |> descriptions() == ["Netherlands"]
    assert tag |> language() |> descriptions() == ["Sign languages"]
  end
end
