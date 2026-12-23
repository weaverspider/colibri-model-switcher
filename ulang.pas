unit uLang;

{ The two interface languages. Every visible text is written next to its
  translation: T('English', 'Italiano'). }

{$mode objfpc}{$H+}

interface

type
  TLang = (lgEnglish, lgItalian);

var
  Lang: TLang = lgEnglish;

function T(const En, It: string): string;
function LangCode: string;
{ 'en' or 'it'; anything else means the language of Windows }
procedure SetLang(const Code: string);

implementation

uses
  Windows, SysUtils;

function GetUserDefaultUILanguage: Word; stdcall; external 'kernel32.dll';

function T(const En, It: string): string;
begin
  if Lang = lgItalian then
    Result := It
  else
    Result := En;
end;

function LangCode: string;
begin
  Result := T('en', 'it');
end;

procedure SetLang(const Code: string);
begin
  if Code = 'it' then
    Lang := lgItalian
  else if Code = 'en' then
    Lang := lgEnglish
  else if GetUserDefaultUILanguage and $3FF = LANG_ITALIAN then
    Lang := lgItalian
  else
    Lang := lgEnglish;
  { numbers follow the language of the text around them }
  DefaultFormatSettings.DecimalSeparator := T('.', ',')[1];
  DefaultFormatSettings.ThousandSeparator := T(',', '.')[1];
end;

end.
