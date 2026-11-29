# Checks how priv/language-subtag-registry is parsed, through the public API.
# The record-jar format (RFC 5646 section 3.1.1) folds long field bodies onto
# continuation lines and lets some fields repeat, and both are easy to get
# quietly wrong.
defmodule LangTags.RegistryTest do
  use ExUnit.Case, async: true

  alias LangTags.SubTag

  @fields ~w(Added Comments Deprecated Description Macrolanguage Preferred-Value Prefix Scope Subtag Suppress-Script Tag Type)

  defp record(code, type), do: LangTags.type(code, type)["Record"]

  describe "folded lines" do
    test "a description folded onto a second line is read as one description" do
      assert "ia" |> LangTags.language() |> SubTag.descriptions() == [
               "Interlingua (IALA)",
               "Interlingua (International Auxiliary Language Association)"
             ]
    end

    test "the tail of a folded description is not filed under comments" do
      assert "ia" |> LangTags.language() |> SubTag.comments() == []
    end

    test "a comment folded over several lines is read as one comment" do
      assert "biske" |> LangTags.type("variant") |> SubTag.comments() == [
               "The dialect of San Giorgio/Bila is one of the four major local dialects of Resian"
             ]
    end

    test "a continuation line containing ': ' stays part of the field it continues" do
      assert [comment] = "baku1926" |> LangTags.type("variant") |> SubTag.comments()
      assert comment =~ "Also known as: New Turkic Alphabet"
    end

    test "no record carries a field the registry format does not define" do
      for {code, type} <- LangTags.Registry.subtag_keys() do
        assert Map.keys(LangTags.Registry.subtag(code, type)) -- @fields == [],
               "unexpected field on the #{type} subtag '#{code}'"
      end
    end
  end

  describe "repeated fields" do
    test "every Prefix of a variant is kept, in registry order" do
      assert record("1994", "variant")["Prefix"] ==
               ~w(sl-rozaj sl-rozaj-biske sl-rozaj-njiva sl-rozaj-osojs sl-rozaj-solba)
    end

    test "a single Prefix is still a list" do
      assert record("biske", "variant")["Prefix"] == ["sl-rozaj"]
      assert record("yue", "extlang")["Prefix"] == ["zh"]
    end

    test "every Comments field of a record is kept" do
      assert "vaidika" |> LangTags.type("variant") |> SubTag.comments() == [
               "The most ancient dialect of Sanskrit used in verse and prose composed until about the 4th century B.C.E.",
               "Preferred tag is vsn"
             ]
    end
  end
end
