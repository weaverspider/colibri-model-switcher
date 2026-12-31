program ColibriModelli;

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, uMain, uControls, uGdi, uColibri, uLang, uAbout, uParams;

{$R *.res}

begin
  RequireDerivedFormResource := True;
  Application.Title := 'Colibrì Modelli';
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
