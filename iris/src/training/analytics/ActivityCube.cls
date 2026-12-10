/// Cube of the activity of the patient referential: creations, updates and deletions per day (journal <class>training.analytics.Event</class>).
/// Real time like PatientReferentiel (no DSTIME). Lets a single pivot / chart show the series "Création" and "Mise à jour" side by side.
Class training.analytics.ActivityCube Extends %DeepSee.CubeDefinition [ DependsOn = training.analytics.Event, ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="PatientActivite"
  displayName="Activité du référentiel patient"
  description="Un fait par création, mise à jour ou suppression de patient, en temps réel."
  owner="_SYSTEM"
  sourceClass="training.analytics.Event"
  nullReplacement="Non renseigné"
  countMeasureName="Evenements"
  countMeasureCaption="Nombre d'événements"
  defaultListing="Détail">

  <dimension name="Type" displayName="Type d'événement" hasAll="true" allCaption="Tous les événements">
    <hierarchy name="H1">
      <level name="Type" displayName="Type" sourceProperty="type"/>
    </hierarchy>
  </dimension>
  <dimension name="Jour" displayName="Date" sourceProperty="at" type="time" calendar="gregorian" hasAll="true" allCaption="Toutes les dates">
    <hierarchy name="H1">
      <level name="Annee" displayName="Année" timeFunction="Year"/>
      <level name="Mois" displayName="Mois" timeFunction="MonthYear"/>
      <level name="Jour" displayName="Jour" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <dimension name="Heure" displayName="Heure" sourceProperty="at" type="time" calendar="gregorian" hasAll="true" allCaption="Toutes les heures">
    <hierarchy name="H1">
      <level name="Heure" displayName="Heure" timeFunction="HourNumber"/>
    </hierarchy>
  </dimension>

  <listing name="Détail" displayName="Derniers événements" disabled="false"
    fieldList="at AS Quand,type AS Type,IPP,patient AS Patient" orderBy="at DESC"/>

</cube>
}

}
