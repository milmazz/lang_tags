defmodule LangTagsTest do
  use ExUnit.Case

  alias LangTags, as: L
  alias LangTags.SubTag, as: ST

  doctest L

  test "all/1 returns every registered subtag of the requested type" do
    scripts = L.all("script")

    assert {"latn", "script"} in scripts
    assert {"arab", "script"} in scripts
    assert Enum.all?(scripts, fn {_code, type} -> type == "script" end)
  end

  test "all/1 excludes subtags of other types" do
    scripts = L.all("script")

    refute {"en", "language"} in scripts
    refute {"gb", "region"} in scripts
    refute Enum.any?(scripts, fn {code, _type} -> code == "en" end)
  end

  test "all/1 distinguishes types that share a code" do
    # 'in' is registered twice: the (deprecated) Indonesian language, and India
    # as a region. Filtering must key on the type, not the code alone.
    assert {"in", "language"} in L.all("language")
    assert {"in", "region"} in L.all("region")
  end

  test "all/1 returns lowercase codes" do
    assert Enum.all?(L.all("region"), fn {code, _type} -> code == String.downcase(code) end)
  end

  test "all/1 includes deprecated subtags" do
    # Moldovan is deprecated but still registered, so it is still listed.
    assert {"mo", "language"} in L.all("language")
  end

  test "all/1 rejects types that are not subtag types" do
    # Grandfathered and redundant records are tags, not subtags.
    assert_raise FunctionClauseError, fn -> L.all("grandfathered") end
    assert_raise FunctionClauseError, fn -> L.all("wubble") end
  end

  test "date/0 returns file date" do
    assert L.date() =~ ~r/\d{4}-\d{2}-\d{2}/
  end

  test "type/2 returns subtag by type" do
    subtag = L.type("Latn", "script")

    assert ST.format(subtag) == "Latn"
    assert ST.type(subtag) == "script"

    refute L.type("en", "script")
  end

  test "region/1 returns subtag by region" do
    subtag = L.region("IQ")

    assert ST.format(subtag) == "IQ"
    assert ST.type(subtag) == "region"

    refute L.region("en")
  end

  test "language/1 returns subtag by language" do
    subtag = L.language("en")

    assert ST.format(subtag) == "en"
    assert ST.type(subtag) == "language"

    refute L.language("GB")
  end

  test "languages/1 returns all languages for macrolanguage" do
    subtags = L.languages("zh")
    assert Enum.any?(subtags)

    assert_raise ArgumentError, ~r/is not a valid macrolanguage./, fn ->
      L.languages("en")
    end
  end

  test "search/1 matches descriptions" do
    subtags = L.search("Maltese")
    assert Enum.any?(subtags)

    assert subtags |> List.first() |> ST.type() == "language"
    assert subtags |> List.first() |> ST.format() == "mt"
    assert subtags |> Enum.at(1) |> ST.type() == "language"
    assert subtags |> Enum.at(1) |> ST.format() == "mdl"
    assert subtags |> Enum.at(2) |> ST.type() == "extlang"
    assert subtags |> Enum.at(2) |> ST.format() == "mdl"

    subtags = L.search("Gibberish")
    assert subtags == []
  end

  test "search/1 puts exact match at the top" do
    subtags = L.search("Dari")
    assert Enum.any?(subtags)

    assert subtags |> List.first() |> ST.type() == "language"
    assert subtags |> List.first() |> ST.format() == "prs"
  end

  test "search/2 ignores case, including outside ASCII" do
    lower = L.search("bokmål")

    assert Enum.map(lower, & &1["Subtag"]) == ["nb", "moderat", "radikalt"]
    assert L.search("BOKMÅL") == lower
    assert L.search("Bokmål") == lower
  end

  test "search/2 lists exact matches first, then the rest in registry order" do
    # 'tlh' and the tag 'i-klingon' are described as exactly "Klingon"; the
    # script 'piqd' only mentions it, though it comes before the tag in the
    # registry.
    codes = "Klingon" |> L.search(true) |> Enum.map(&(&1["Subtag"] || &1["Tag"]))

    assert codes == ["tlh", "i-klingon", "piqd"]
  end

  test "search/2 leaves out grandfathered and redundant tags unless asked" do
    refute Enum.any?(L.search("Klingon"), &Map.has_key?(&1, "Tag"))
    assert Enum.any?(L.search("Klingon", true), &Map.has_key?(&1, "Tag"))
  end

  test "search/2 does not match across two descriptions of one record" do
    # 'ro' is described as "Romanian", "Moldavian" and "Moldovan". However
    # the descriptions are stored, they are searched one at a time.
    assert L.search("Romanian") != []
    assert L.search("Romanian\nMoldavian") == []
    assert L.search("RomanianMoldavian") == []
  end

  test "search/2 matches every subtag for an empty string" do
    assert length(L.search("")) == length(LangTags.Registry.subtag_keys())
  end

  test "search/2 with a Regex is case-sensitive unless the pattern says otherwise" do
    assert L.search(~r/^klingon$/) == []
    assert ~r/^klingon$/i |> L.search() |> Enum.map(&ST.format/1) == ["tlh"]
  end

  test "subtags/1 returns subtags" do
    subtags = L.subtags("whatever")
    assert subtags == []

    subtags = L.subtags("mt")
    assert Enum.count(subtags) == 2
    assert subtags |> List.first() |> ST.type() == "language"
    assert subtags |> List.first() |> ST.format() == "mt"
    assert subtags |> Enum.at(1) |> ST.type() == "region"
    assert subtags |> Enum.at(1) |> ST.format() == "MT"
  end

  describe "codes inside a private-use range" do
    # The registry reserves four ranges with a single record each: qaa..qtz
    # (language), Qaaa..Qabx (script), and QM..QZ and XA..XZ (region).
    test "language/1 resolves a code to the range's record" do
      subtag = L.language("qab")

      assert subtag["Subtag"] == "qab"
      assert ST.format(subtag) == "qab"
      assert ST.scope(subtag) == "private-use"
      assert ST.descriptions(subtag) == ["Private use"]
    end

    test "script/1 and region/1 resolve a code and format it by its type" do
      assert "qaaa" |> L.script() |> ST.format() == "Qaaa"
      assert "xa" |> L.region() |> ST.format() == "XA"
      assert "QZ" |> L.region() |> ST.descriptions() == ["Private use"]
    end

    test "the ends of a range are included and its neighbours are not" do
      assert L.language("qaa")
      assert L.language("qtz")
      refute "qua" |> L.language() |> ST.scope() == "private-use"
      assert L.script("qabx")
      refute L.script("qaby")
      assert L.region("qm")
      refute L.region("ql")
    end

    test "a code that sorts inside a range but is not made of letters is not in it" do
      refute L.language("qa{")
      refute L.language("qa1")
    end

    test "types/1 reports the type of the range" do
      assert L.types("qab") == ["language"]
      assert L.types("Qaaa") == ["script"]
      assert L.types("XA") == ["region"]
    end

    test "types/1 merges a range with a code registered on its own" do
      # 'qu' is Quechua, and also falls inside the QM..QZ region range.
      assert L.types("qu") == ["language", "region"]
      assert "qu" |> L.subtags() |> Enum.map(&ST.type/1) == ["language", "region"]
    end

    test "filter/1 no longer reports them as unregistered" do
      assert L.filter(["qab", "xa", "qaaa", "wubble"]) == ["wubble"]
    end

    test "the predicates of LangTags.SubTag agree" do
      assert ST.language?("qab")
      assert ST.script?("Qaaa")
      assert ST.region?("XA")
      assert ST.private_use?("qab")
      refute ST.private_use?("en")
    end
  end

  test "check/1 checks tag validity" do
    assert L.check("en")
    refute L.check("mo")
  end

  test "gets tag" do
    assert L.tags("en") == %{"Tag" => "en"}

    assert "en-gb" |> L.tags() |> LangTags.Tag.format() == "en-GB"
  end
end
