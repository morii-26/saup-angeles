enum ResponderRole {
  policeOfficer('Police Officer'),
  firefighter('Firefighter'),
  paramedic('Paramedic'),
  emt('EMT'),
  rescuePersonnel('Rescue Personnel');

  const ResponderRole(this.displayName);

  final String displayName;
}