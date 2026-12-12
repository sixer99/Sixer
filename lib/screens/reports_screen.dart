import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:excel_community/excel_community.dart';
import 'package:file_saver/file_saver.dart';
import 'package:printing/printing.dart';

import '../services/supabase_match_service.dart';
import '../services/supabase_team_group_service.dart';

class ReportsScreen extends StatefulWidget {
  final String tournamentId;
  final String tournamentName;
  const ReportsScreen({super.key, required this.tournamentId, required this.tournamentName});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _matches = SupabaseMatchService();
  final _teams = SupabaseTeamGroupService();
  bool _loading = true;
  bool _busy = false;
  List<Map<String,dynamic>> _matchList = [];
  List<Map<String,dynamic>> _teamList = [];
  String? _selectedMatchId;
  Future<List<Map<String,dynamic>>>? _mvpFuture;
  Map<String,String> _teamNames = {};

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(()=>_loading=true);
    try {
      final results=await Future.wait([
        _matches.getMatches(widget.tournamentId),
        _teams.getTeams(widget.tournamentId),
      ]);
      if(!mounted)return;
      setState((){
        _matchList=results[0].where((m)=>m['is_friendly']!=true).toList();_teamList=results[1];
        _teamNames={for(final t in _teamList)t['teamId'].toString():t['teamName'].toString()};
        _selectedMatchId=_matchList.isEmpty?null:_matchList.first['id'].toString();
        _loading=false;
      });
      _mvpFuture=_buildMvpRows();
      if(mounted)setState((){});
    }catch(e){if(mounted)setState(()=>_loading=false);_message('Could not load reports data: $e');}
  }

  Map<String,dynamic>? get _selectedMatch {
    for(final m in _matchList){if(m['id'].toString()==_selectedMatchId)return m;}
    return null;
  }

  Future<Map<String,dynamic>> _matchData(Map<String,dynamic> match) async {
    final inningsCount=(match['innings_per_team'] as int? ?? 1)*2;
    final innings=<Map<String,dynamic>>[];
    final ballRows=<List<String>>[];
    final partnershipRows=<List<String>>[];
    final partnershipPlayerKeys=<List<String>>[];
    final fieldingStats=<String,int>{};
    final fieldingCounts=<String,Map<String,int>>{};
    final playerNames=<String,String>{};
    String playerKey(dynamic idValue,String name){final id=(idValue??'').toString().trim();return id.isNotEmpty?'id:$id':'name:$name';}
    void awardFielding(dynamic idValue,dynamic nameValue,String type){
      final name=(nameValue??'').toString().trim();if(name.isEmpty)return;
      final key=playerKey(idValue,name);playerNames[key]=name;
      fieldingStats[key]=(fieldingStats[key]??0)+1;
      final row=fieldingCounts.putIfAbsent(key,()=>{'catches':0,'runouts':0,'stumpings':0});
      row[type]=row[type]!+1;
    }
    final teamTotals=<String,Map<String,int>>{};
    for(var n=1;n<=inningsCount;n++){
      final events=await _matches.getBallEvents(match['id'].toString(),n,isSuperOver:false);
      if(events.isEmpty)continue;
      final teamId=events.first['batting_team_id'].toString();
      final summary={'runs':0,'wickets':0,'balls':0};
      final batters=<String,Map<String,int>>{};
      final bowlers=<String,Map<String,int>>{};
      final overConceded=<String,Map<int,int>>{};
      final overLegalBalls=<String,Map<int,int>>{};
      final dismissedNames=<String>{};
      final retiredHurtNames=<String>{};
      String? partnershipKey;
      String partnershipLabel='';
      var partnershipRuns=0;
      var partnershipBalls=0;
      var partnershipWickets=0;
      var partnershipMemberKeys=<String>[];
      void flushPartnership(){
        if(partnershipKey==null)return;
        partnershipRows.add([n.toString(),partnershipLabel,partnershipRuns.toString(),partnershipBalls.toString(),partnershipWickets.toString()]);
        partnershipPlayerKeys.add(List<String>.from(partnershipMemberKeys));
        partnershipKey=null;partnershipLabel='';partnershipRuns=0;partnershipBalls=0;partnershipWickets=0;partnershipMemberKeys=[];
      }
      for(final e in events){
        final batter=(e['striker_name']??'Unknown').toString();
        final nonStriker=(e['non_striker_name']??'Unknown').toString();
        final bowler=(e['bowler_name']??'Unknown').toString();
        final batterKey=playerKey(e['striker_player_id'],batter),nonStrikerKey=playerKey(e['non_striker_player_id'],nonStriker),bowlerKey=playerKey(e['bowler_player_id'],bowler);
        playerNames[batterKey]=batter;playerNames[nonStrikerKey]=nonStriker;playerNames[bowlerKey]=bowler;
        final batterRuns=e['batter_runs'] as int? ?? 0;
        final extras=e['extra_runs'] as int? ?? 0;
        final penalty=e['penalty_runs'] as int? ?? 0;
        final extraType=(e['extra_type']??'none').toString();
        final note=(e['note']??'').toString();
        final wicketType=(e['wicket_type']??'').toString();
        final nonDelivery=['manual_add_runs','manual_penalty','retired_hurt_batter','retired_hurt_bowler'].contains(note)||wicketType=='retired';
        final runs=batterRuns+extras-penalty;
        summary['runs']=summary['runs']!+runs;
        if(e['is_wicket']==true){summary['wickets']=summary['wickets']!+1;final outName=(e['dismissed_batter_name']??'').toString();if(outName.isNotEmpty)dismissedNames.add(playerKey(e['dismissed_batter_player_id'],outName));}
        if(note=='retired_hurt_batter'){final outName=(e['dismissed_batter_name']??'').toString();if(outName.isNotEmpty){final outKey=playerKey(e['dismissed_batter_player_id'],outName);retiredHurtNames.add(outKey);playerNames[outKey]=outName;batters.putIfAbsent(outKey,()=>{'runs':0,'balls':0,'4s':0,'6s':0,'dots':0,'highest':0,'notOut':0,'innings':0,'30s':0,'50s':0,'100s':0});}}
        if(e['counts_as_legal_ball']==true)summary['balls']=summary['balls']!+1;
        if(!nonDelivery){
          final pairMembers=[batterKey,nonStrikerKey]..sort();
          final pairKey=pairMembers.join('|');
          if(partnershipKey!=pairKey){flushPartnership();partnershipKey=pairKey;partnershipLabel='$batter & $nonStriker';partnershipMemberKeys=List<String>.from(pairMembers);}
          partnershipRuns+=batterRuns+extras;
          if(e['counts_as_legal_ball']==true)partnershipBalls++;
          if(e['is_wicket']==true){partnershipWickets++;flushPartnership();}
        }
        final batterName=wicketType=='retired'?(e['dismissed_batter_name']??batter).toString():batter;
        final statsBatterKey=wicketType=='retired'?playerKey(e['dismissed_batter_player_id'],batterName):batterKey;
        playerNames[statsBatterKey]=batterName;
        if(!['manual_add_runs','manual_penalty','retired_hurt_batter','retired_hurt_bowler'].contains(note)){
          final bat=batters.putIfAbsent(statsBatterKey,()=>{'runs':0,'balls':0,'4s':0,'6s':0,'dots':0,'highest':0,'notOut':0,'innings':0,'30s':0,'50s':0,'100s':0});
          bat['runs']=bat['runs']!+batterRuns;
          if(extraType!='wide' && wicketType!='retired')bat['balls']=bat['balls']!+1;
          if(batterRuns==4)bat['4s']=bat['4s']!+1;
          if(batterRuns==6)bat['6s']=bat['6s']!+1;
          if(e['counts_as_legal_ball']==true && batterRuns==0 && extras==0 && extraType=='none')bat['dots']=bat['dots']!+1;
          if(!nonDelivery)batters.putIfAbsent(nonStrikerKey,()=>{'runs':0,'balls':0,'4s':0,'6s':0,'dots':0,'highest':0,'notOut':0,'innings':0,'30s':0,'50s':0,'100s':0});
        }
        if(!nonDelivery){
          final bowlRuns=(extraType=='wide'||extraType=='no_ball')?extras:batterRuns;
          final bowl=bowlers.putIfAbsent(bowlerKey,()=>{'runs':0,'wickets':0,'balls':0,'maidens':0,'dotBalls':0,'wides':0,'noBalls':0,'3w':0,'5w':0,'bestWickets':0,'bestRuns':0});
          bowl['runs']=bowl['runs']!+bowlRuns;
          if(e['counts_as_legal_ball']==true)bowl['balls']=bowl['balls']!+1;
          if(extraType=='wide')bowl['wides']=bowl['wides']!+extras;
          if(extraType=='no_ball')bowl['noBalls']=bowl['noBalls']!+extras;
          if(e['counts_as_legal_ball']==true && bowlRuns==0)bowl['dotBalls']=bowl['dotBalls']!+1;
          const credited={'bowled','caught','lbw','stumped','hit_wicket'};
          if(e['is_wicket']==true && credited.contains(wicketType))bowl['wickets']=bowl['wickets']!+1;
          final over=e['over_number'] as int? ?? 0;
          overConceded.putIfAbsent(bowlerKey,()=>{})[over]=(overConceded[bowlerKey]?[over]??0)+bowlRuns;
          if(e['counts_as_legal_ball']==true)overLegalBalls.putIfAbsent(bowlerKey,()=>{})[over]=(overLegalBalls[bowlerKey]?[over]??0)+1;
        }
        if(e['is_wicket']==true && ['caught','one_hand_one_bounce'].contains(wicketType))awardFielding(e['fielder_player_id'],e['fielder_name'],'catches');
        if(e['is_wicket']==true && wicketType=='stumped')awardFielding(e['wicketkeeper_player_id'],e['wicketkeeper_name'],'stumpings');
        if(e['is_wicket']==true && wicketType=='run_out')awardFielding(e['fielder_player_id'],e['fielder_name'],'runouts');
        ballRows.add([n.toString(),e['over_number'].toString(),e['ball_number'].toString(),batter,bowler,batterRuns.toString(),extras.toString(),extraType,(e['is_wicket']==true?'W':'').toString(),wicketType,(e['dismissed_batter_name']??'').toString()]);
      }
      flushPartnership();
      for(final entry in batters.entries){
        final row=entry.value;row['highest']=row['runs']!;row['innings']=1;
        row['notOut']=dismissedNames.contains(entry.key)?0:1;
        if(retiredHurtNames.contains(entry.key))row['notOut']=1;
        final r=row['runs']!;
        if(r>=100)row['100s']=1;else if(r>=50)row['50s']=1;else if(r>=30)row['30s']=1;
      }
      for(final entry in bowlers.entries){
        final overRuns=overConceded[entry.key]??{};
        final overBalls=overLegalBalls[entry.key]??{};
        for(final over in overRuns.keys){if((overBalls[over]??0)>=6 && overRuns[over]==0)entry.value['maidens']=entry.value['maidens']!+1;}
        final wickets=entry.value['wickets']!,runs=entry.value['runs']!;
        if(wickets>=5)entry.value['5w']=1;else if(wickets>=3)entry.value['3w']=1;
        entry.value['bestWickets']=wickets;entry.value['bestRuns']=runs;
      }
      final total=teamTotals.putIfAbsent(teamId,()=>{'runs':0,'wickets':0,'balls':0});
      total['runs']=total['runs']!+summary['runs']!;
      total['wickets']=total['wickets']!+summary['wickets']!;
      total['balls']=total['balls']!+summary['balls']!;
      innings.add({'innings':n,'teamId':teamId,'teamName':_teamNames[teamId]??'Team','runs':summary['runs'],'wickets':summary['wickets'],'balls':summary['balls'],'batters':batters,'bowlers':bowlers});
    }
    return {'innings':innings,'ballRows':ballRows,'partnershipRows':partnershipRows,'partnershipPlayerKeys':partnershipPlayerKeys,'fieldingStats':fieldingStats,'fieldingCounts':fieldingCounts,'playerNames':playerNames,'teamTotals':teamTotals};
  }

  List<List<String>> _inningsRows(Map<String,dynamic> data) {
    final rows=<List<String>>[['Innings','Batting Team','Score','Overs']];
    for(final i in data['innings'] as List<Map<String,dynamic>>){
      final balls=i['balls'] as int;
      rows.add([i['innings'].toString(),i['teamName'].toString(),'${i['runs']}/${i['wickets']}','${balls~/6}.${balls%6}']);
    }
    return rows;
  }

  Future<void> _exportMatchPdf(String title) async {
    final match=_selectedMatch;if(match==null)return;
    final data=await _matchData(match);
    final doc=pw.Document();
    final rows=_inningsRows(data);
    final teamAId=match['team_a_id'].toString(),teamBId=match['team_b_id'].toString();
    final totals=data['teamTotals'] as Map<String,Map<String,int>>;
    final a=totals[teamAId]??{'runs':0,'wickets':0,'balls':0};
    final b=totals[teamBId]??{'runs':0,'wickets':0,'balls':0};
    final aName=_teamNames[teamAId]??'Team A',bName=_teamNames[teamBId]??'Team B';
    final tossWinner=match['toss_winner_team_id']?.toString();
    final tossDecision=(match['toss_decision']??'bat').toString();
    final battingFirstId=match['batting_first_team_id']?.toString();
    final aBattingFirst=battingFirstId!=null?battingFirstId==teamAId:(tossWinner==teamAId&&tossDecision=='bat')||(tossWinner==teamBId&&tossDecision=='bowl');
    String resultLabel='Match tied';
    if(match['result_type']=='walkover'){
      final winnerId=match['walkover_winner_team_id']?.toString();
      resultLabel='${winnerId==teamAId?aName:bName} won by Walkover (W/O)';
    }else if (a['runs']! != b['runs']!) {
      final winnerId = a['runs']! > b['runs']! ? teamAId : teamBId;
      final winnerName=winnerId==teamAId?aName:bName;
      final margin=(a['runs']!-b['runs']!).abs();
      final chasingId=aBattingFirst?teamBId:teamAId;
      if(winnerId==chasingId){final wicketsLeft=10-(winnerId==teamAId?a['wickets']!:b['wickets']!);resultLabel='$winnerName won by $wicketsLeft wickets';}
      else{resultLabel='$winnerName won by $margin runs';}
    }
    if((match['innings_per_team'] as int? ?? 1)==1){
      final correctedTarget=await _matches.getTargetCorrection(match['id'].toString(),2);
      final secondInnings=(data['innings'] as List<Map<String,dynamic>>).where((i)=>i['innings']==2).toList();
      if(correctedTarget!=null && secondInnings.isNotEmpty){
        final chasingId=secondInnings.first['teamId'].toString();
        final otherId=chasingId==teamAId?teamBId:teamAId;
        final chasingScore=totals[chasingId]??{'runs':0,'wickets':0,'balls':0};
        final winnerId=chasingScore['runs']!>=correctedTarget?chasingId:otherId;
        final winnerName=winnerId==teamAId?aName:bName;
        if(winnerId==chasingId){
          final wicketsLeft=(match['wickets_limit'] as int? ?? 10)-chasingScore['wickets']!;
          resultLabel='$winnerName won by $wicketsLeft wickets (corrected target)';
        }else{
          resultLabel='$winnerName won by ${correctedTarget-chasingScore['runs']!} runs (corrected target)';
        }
      }
    }
    final firstInnings=(data['innings'] as List<Map<String,dynamic>>).where((i)=>i['innings']==1).toList();
    final targetCorrection=await _matches.getTargetCorrection(match['id'].toString(),2);
    final targetValue=targetCorrection??(firstInnings.isNotEmpty?(firstInnings.first['runs'] as int)+1:null);
    final secondInningsExists=(data['innings'] as List<Map<String,dynamic>>).any((i)=>i['innings']==2);
    final widgets=<pw.Widget>[
      pw.Header(level:0,child:pw.Text(title)),
      pw.Text(widget.tournamentName,style:pw.TextStyle(fontSize:14,fontWeight:pw.FontWeight.bold)),
      pw.Text('$aName vs $bName'),
      pw.Text('Format: ${match['match_format']??'Other'} • Status: ${match['status']??'scheduled'}'),
      if(targetValue!=null && (secondInningsExists || match['status']=='live'))pw.Text('Second Innings Target: '+targetValue.toString()+(targetCorrection!=null?' (Corrected • Old Scoring Mistake)':'')),
      if(title=='Match Result' || match['result_type']=='walkover')pw.Text(resultLabel,style:pw.TextStyle(fontSize:15,fontWeight:pw.FontWeight.bold)),
      pw.SizedBox(height:12),
      pw.TableHelper.fromTextArray(headers:rows.first,data:rows.skip(1).toList()),
    ];
    if(match['result_type']!='walkover' && (title=='Match Scorecard' || title=='Full Match Statistics')){
      for(final inning in data['innings'] as List<Map<String,dynamic>>){
        widgets.add(pw.SizedBox(height:14));
        widgets.add(pw.Header(level:1,child:pw.Text('Innings ${inning['innings']} • ${inning['teamName']} ${inning['runs']}/${inning['wickets']}')));
        final playerNames=data['playerNames'] as Map<String,String>;
        final batters=inning['batters'] as Map<String,Map<String,int>>;
        final battingRows=<List<String>>[['Batter','Runs','Balls','4s','6s','Dots','NO','30s','50s','100s','SR']];
        for(final entry in batters.entries){final p=entry.value;final balls=p['balls']!;final sr=balls>0?p['runs']!*100.0/balls:0.0;battingRows.add([playerNames[entry.key]??entry.key,p['runs'].toString(),balls.toString(),p['4s'].toString(),p['6s'].toString(),p['dots'].toString(),p['notOut'].toString(),p['30s'].toString(),p['50s'].toString(),p['100s'].toString(),sr.toStringAsFixed(2)]);}
        widgets.add(pw.TableHelper.fromTextArray(headers:battingRows.first,data:battingRows.skip(1).toList()));
        final bowlers=inning['bowlers'] as Map<String,Map<String,int>>;
        final bowlingRows=<List<String>>[['Bowler','Runs','Legal Balls','Overs','M','W','Dots','3W','5W','Wides','NB','Best']];
        for(final entry in bowlers.entries){final p=entry.value;final balls=p['balls']!;bowlingRows.add([playerNames[entry.key]??entry.key,p['runs'].toString(),balls.toString(),'${balls~/6}.${balls%6}',p['maidens'].toString(),p['wickets'].toString(),p['dotBalls'].toString(),p['3w'].toString(),p['5w'].toString(),p['wides'].toString(),p['noBalls'].toString(),'${p['bestWickets']}/${p['bestRuns']}']);}
        widgets.add(pw.SizedBox(height:8));
        widgets.add(pw.TableHelper.fromTextArray(headers:bowlingRows.first,data:bowlingRows.skip(1).toList()));
      }
    }
    if(title=='Full Match Statistics' && match['result_type']!='walkover'){
      widgets.add(pw.SizedBox(height:16));
      widgets.add(pw.Header(level:1,child:pw.Text('Ball-by-Ball Ledger')));
      final ballRows=<List<String>>[['Inn','Over','Ball','Batter','Bowler','Runs','Extras','Extra Type','Wicket','Dismissal','Dismissed Batter'],...(data['ballRows'] as List<List<String>>)];
      widgets.add(pw.TableHelper.fromTextArray(headers:ballRows.first,data:ballRows.skip(1).toList()));
    }
    final reportPageFormat=(title=='Match Scorecard'||title=='Full Match Statistics')?PdfPageFormat.a4.landscape:PdfPageFormat.a4;
    doc.addPage(pw.MultiPage(pageFormat:reportPageFormat,build:(ctx)=>widgets));
    await _savePdf(doc,'${_safeName(title)}_${_safeName(match['match_name']?.toString()??'Match')}');
  }

  Future<void> _exportMatchExcel(String title) async {
    final match=_selectedMatch;if(match==null)return;
    final data=await _matchData(match);
    final workbook=Excel.createExcel();
    if(title=='Partnerships'){
      workbook.rename('Sheet1','Partnerships');
      final sheet=workbook['Partnerships'];
      sheet.appendRow(['Innings','Batter Pair','Partnership Runs','Legal Balls','Wickets'].map((v)=>TextCellValue(v)).toList());
      for(final row in data['partnershipRows'] as List<List<String>>){sheet.appendRow(row.map((v)=>TextCellValue(v)).toList());}
    }else{
      workbook.rename('Sheet1','Innings Summary');
      final summary=workbook['Innings Summary'];
      for(final row in _inningsRows(data)){summary.appendRow(row.map((v)=>TextCellValue(v)).toList());}
      for(final inning in data['innings'] as List<Map<String,dynamic>>){
        final n=inning['innings'];
        final batting=workbook['Innings $n Batting'];
        batting.appendRow(['Batter','Runs','Balls','4s','6s','Dots','Not Out','30s','50s','100s','Strike Rate'].map((v)=>TextCellValue(v)).toList());
        final playerNames=data['playerNames'] as Map<String,String>;
        final batters=inning['batters'] as Map<String,Map<String,int>>;
        for(final entry in batters.entries){final p=entry.value;final balls=p['balls']!;final sr=balls>0?p['runs']!*100.0/balls:0.0;batting.appendRow([TextCellValue(playerNames[entry.key]??entry.key),IntCellValue(p['runs']!),IntCellValue(balls),IntCellValue(p['4s']!),IntCellValue(p['6s']!),IntCellValue(p['dots']!),IntCellValue(p['notOut']!),IntCellValue(p['30s']!),IntCellValue(p['50s']!),IntCellValue(p['100s']!),TextCellValue(sr.toStringAsFixed(2))]);}
        final bowling=workbook['Innings $n Bowling'];
        bowling.appendRow(['Bowler','Runs Conceded','Legal Balls','Overs','Maidens','Wickets','Dots','3W','5W','Wides','No Balls','Best Bowling'].map((v)=>TextCellValue(v)).toList());
        final bowlers=inning['bowlers'] as Map<String,Map<String,int>>;
        for(final entry in bowlers.entries){final p=entry.value;final ballsCount=p['balls']!;bowling.appendRow([TextCellValue(playerNames[entry.key]??entry.key),IntCellValue(p['runs']!),IntCellValue(ballsCount),TextCellValue('${ballsCount~/6}.${ballsCount%6}'),IntCellValue(p['maidens']!),IntCellValue(p['wickets']!),IntCellValue(p['dotBalls']!),IntCellValue(p['3w']!),IntCellValue(p['5w']!),IntCellValue(p['wides']!),IntCellValue(p['noBalls']!),TextCellValue('${p['bestWickets']}/${p['bestRuns']}')]);}
      }
      final balls=workbook['Ball by Ball'];
      balls.appendRow(['Innings','Over','Ball','Batter','Bowler','Batter Runs','Extras','Extra Type','Wicket','Dismissal','Dismissed Batter'].map((v)=>TextCellValue(v)).toList());
      for(final row in data['ballRows'] as List<List<String>>){balls.appendRow(row.map((v)=>TextCellValue(v)).toList());}
    }
    final bytes=workbook.save();
    if(bytes==null)throw Exception('Excel workbook could not be generated.');
    await _saveExcel(Uint8List.fromList(bytes),'${_safeName(title)}_${_safeName(match['match_name']?.toString()??'Match')}');
  }

  Future<void> _exportPartnershipsPdf() async {
    final match=_selectedMatch;if(match==null)return;
    final data=await _matchData(match);
    final rows=<List<String>>[['Innings','Batter Pair','Partnership Runs','Legal Balls','Wickets'],...(data['partnershipRows'] as List<List<String>>)];
    final doc=pw.Document();
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('Partnerships Report')),
      pw.Text(widget.tournamentName),
      pw.Text((match['match_name']??'Match').toString()),
      pw.TableHelper.fromTextArray(headers:rows.first,data:rows.skip(1).toList()),
    ]));
    await _savePdf(doc,'Partnerships_${_safeName(match['match_name']?.toString()??'Match')}');
  }

  Future<List<Map<String,dynamic>>> _buildPointsTable() async {
    final rows=<String,Map<String,dynamic>>{};
    for(final team in _teamList){
      final id=team['teamId'].toString();
      rows[id]={'team':team['teamName'].toString(),'played':0,'won':0,'lost':0,'tied':0,'nr':0,'points':0,'runsFor':0,'ballsFor':0,'runsAgainst':0,'ballsAgainst':0};
    }
    for(final match in _matchList.where((m)=>['completed','abandoned'].contains(m['status']))){
      final a=match['team_a_id'].toString(),b=match['team_b_id'].toString();
      if(!rows.containsKey(a)||!rows.containsKey(b))continue;
      if(match['status']=='abandoned'){
        for(final id in [a,b]){rows[id]!['played']++;rows[id]!['nr']++;rows[id]!['points']++;}
        continue;
      }
      final data=await _matchData(match);
      final resultLabel=await _resultLabelForMatch(match,data);
      final totals=data['teamTotals'] as Map<String,Map<String,int>>;
      final aScore=totals[a]??{'runs':0,'wickets':0,'balls':0};
      final bScore=totals[b]??{'runs':0,'wickets':0,'balls':0};
      final allocated=(match['overs_per_innings'] as int? ?? 0)*6;
      final aBalls=aScore['wickets']!>=(match['wickets_limit'] as int? ?? 10)&&allocated>0?allocated:aScore['balls']!;
      final bBalls=bScore['wickets']!>=(match['wickets_limit'] as int? ?? 10)&&allocated>0?allocated:bScore['balls']!;
      final isGroup=(match['match_stage']??'Group').toString().toLowerCase()=='group';
      if(isGroup){
        rows[a]!['runsFor']+=aScore['runs']!;rows[a]!['ballsFor']+=aBalls;
        rows[a]!['runsAgainst']+=bScore['runs']!;rows[a]!['ballsAgainst']+=bBalls;
        rows[b]!['runsFor']+=bScore['runs']!;rows[b]!['ballsFor']+=bBalls;
        rows[b]!['runsAgainst']+=aScore['runs']!;rows[b]!['ballsAgainst']+=aBalls;
      }
      var winnerId = match['result_type']=='walkover' ? match['walkover_winner_team_id']?.toString() : aScore['runs']! > bScore['runs']! ? a : aScore['runs']! < bScore['runs']! ? b : null;
      if(match['result_type']!='walkover' && (match['innings_per_team'] as int? ?? 1)==1){
        final correctedTarget=await _matches.getTargetCorrection(match['id'].toString(),2);
        if(correctedTarget!=null){
          final secondEvents=await _matches.getBallEvents(match['id'].toString(),2,isSuperOver:false);
          if(secondEvents.isNotEmpty){
            final chasingId=secondEvents.first['batting_team_id'].toString();
            final otherId=chasingId==a?b:a;
            final chasingRuns=totals[chasingId]?['runs']??0;
            winnerId=chasingRuns>=correctedTarget?chasingId:otherId;
          }
        }
      }
      if(winnerId==null){
        for(var round=5;;round+=2){
          final first=await _matches.getBallEvents(match['id'].toString(),round,isSuperOver:true);
          final second=await _matches.getBallEvents(match['id'].toString(),round+1,isSuperOver:true);
          if(first.isEmpty||second.isEmpty)break;
          int runs(List<Map<String,dynamic>> events)=>events.fold<int>(0,(sum,e)=>sum+(e['batter_runs'] as int? ?? 0)+(e['extra_runs'] as int? ?? 0)-(e['penalty_runs'] as int? ?? 0));
          final firstRuns=runs(first),secondRuns=runs(second);
          if(firstRuns!=secondRuns){winnerId=firstRuns>secondRuns?first.first['batting_team_id'].toString():second.first['batting_team_id'].toString();break;}
        }
      }
      for(final id in [a,b]){
        rows[id]!['played']++;
        if(winnerId==null){rows[id]!['tied']++;rows[id]!['points']++;}
        else if(id==winnerId){rows[id]!['won']++;rows[id]!['points']+=2;}
        else{rows[id]!['lost']++;}
      }
    }
    double nrr(Map<String,dynamic> r){
      final f=r['ballsFor'] as int,a=r['ballsAgainst'] as int;
      final fr=f==0?0.0:(r['runsFor'] as int)/(f/6.0);
      final ar=a==0?0.0:(r['runsAgainst'] as int)/(a/6.0);
      return fr-ar;
    }
    final result=rows.values.toList()..sort((a,b){final points=(b['points'] as int).compareTo(a['points'] as int);return points!=0?points:nrr(b).compareTo(nrr(a));});
    for(var i=0;i<result.length;i++){result[i]['rank']=i+1;result[i]['nrr']=nrr(result[i]);}
    return result;
  }

  Future<void> _exportPointsTableExcel() async {
    final table=await _buildPointsTable();
    final workbook=Excel.createExcel();workbook.rename('Sheet1','Points Table');final sheet=workbook['Points Table'];
    sheet.appendRow(['Rank','Team','Played','Won','Lost','Tied','No Result','Points','NRR'].map((v)=>TextCellValue(v)).toList());
    for(final row in table){sheet.appendRow([IntCellValue(row['rank']),TextCellValue(row['team']),IntCellValue(row['played']),IntCellValue(row['won']),IntCellValue(row['lost']),IntCellValue(row['tied']),IntCellValue(row['nr']),IntCellValue(row['points']),TextCellValue((row['nrr'] as double).toStringAsFixed(2))]);}
    final bytes=workbook.save();if(bytes==null)throw Exception('Excel workbook could not be generated.');
    await _saveExcel(Uint8List.fromList(bytes),'Points_Table_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportPointsTablePdf() async {
    final table=await _buildPointsTable();
    final rows=<List<String>>[['Rank','Team','P','W','L','T','NR','Pts','NRR']];
    for(final row in table){rows.add([row['rank'].toString(),row['team'].toString(),row['played'].toString(),row['won'].toString(),row['lost'].toString(),row['tied'].toString(),row['nr'].toString(),row['points'].toString(),(row['nrr'] as double).toStringAsFixed(2)]);}
    final doc=pw.Document();
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('Points Table')),
      pw.Text(widget.tournamentName),
      pw.TableHelper.fromTextArray(headers:rows.first,data:rows.skip(1).toList()),
    ]));
    await _savePdf(doc,'Points_Table_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportFixturesPdf() async {
    final rows=<List<String>>[['Match','Team A','Team B','Format','Stage','Status','Created']];
    for(final m in _matchList){
      rows.add([(m['match_name']??'Match').toString(),_teamNames[m['team_a_id'].toString()]??'Team A',_teamNames[m['team_b_id'].toString()]??'Team B',(m['match_format']??'Other').toString(),(m['match_stage']??'Group').toString(),(m['status']??'scheduled').toString(),(m['created_at']??'').toString().split('T').first]);
    }
    final doc=pw.Document();
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('Fixtures Schedule')),
      pw.Text(widget.tournamentName),
      pw.TableHelper.fromTextArray(headers:rows.first,data:rows.skip(1).toList()),
    ]));
    await _savePdf(doc,'Fixtures_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportTeamWiseExcel() async {
    final table=await _buildPointsTable();
    final workbook=Excel.createExcel();workbook.rename('Sheet1','Team Report');final sheet=workbook['Team Report'];
    sheet.appendRow(['Team','Matches Played','Wins','Losses','Ties','No Result','Points','NRR'].map((v)=>TextCellValue(v)).toList());
    for(final row in table){sheet.appendRow([TextCellValue(row['team']),IntCellValue(row['played']),IntCellValue(row['won']),IntCellValue(row['lost']),IntCellValue(row['tied']),IntCellValue(row['nr']),IntCellValue(row['points']),TextCellValue((row['nrr'] as double).toStringAsFixed(2))]);}
    final bytes=workbook.save();if(bytes==null)throw Exception('Excel workbook could not be generated.');
    await _saveExcel(Uint8List.fromList(bytes),'Team_Wise_${_safeName(widget.tournamentName)}');
  }

  Future<List<Map<String,dynamic>>> _buildMvpRows() async {
    final players=<String,Map<String,dynamic>>{};
    Map<String,dynamic> ensure(String key,String name)=>players.putIfAbsent(key,()=>{'name':name,'runs':0,'balls':0,'wickets':0,'fielding':0,'battingPoints':0,'bowlingPoints':0,'total':0});
    for(final match in _matchList){
      final data=await _matchData(match);
      final playerNames=data['playerNames'] as Map<String,String>;
      final matchBatting=<String,Map<String,int>>{};
      final matchBowling=<String,int>{};
      for(final inning in data['innings'] as List<Map<String,dynamic>>){
        final batters=inning['batters'] as Map<String,Map<String,int>>;
        for(final entry in batters.entries){
          final row=matchBatting.putIfAbsent(entry.key,()=>{'runs':0,'balls':0});
          row['runs']=row['runs']!+entry.value['runs']!;row['balls']=row['balls']!+entry.value['balls']!;
        }
        final bowlers=inning['bowlers'] as Map<String,Map<String,int>>;
        for(final entry in bowlers.entries){matchBowling[entry.key]=(matchBowling[entry.key]??0)+entry.value['wickets']!;}
      }
      for(final entry in matchBatting.entries){
        final p=ensure(entry.key,playerNames[entry.key]??entry.key);final runs=entry.value['runs']!,balls=entry.value['balls']!;
        p['runs']+=runs;p['balls']+=balls;
        var battingPoints=runs>=10?runs~/10:0;
        if(runs>=10 && balls>0 && runs*100/balls>=130)battingPoints++;
        if(runs>=100)battingPoints+=3;else if(runs>=50)battingPoints++;
        p['battingPoints']+=battingPoints;
      }
      for(final entry in matchBowling.entries){
        final p=ensure(entry.key,playerNames[entry.key]??entry.key);p['wickets']+=entry.value;p['bowlingPoints']+=entry.value*2;
      }
      final fielding=data['fieldingStats'] as Map<String,int>;
      for(final entry in fielding.entries){final p=ensure(entry.key,playerNames[entry.key]??entry.key);p['fielding']+=entry.value;}
    }
    final result=players.values.toList();
    for(final p in result){p['total']=(p['battingPoints'] as int)+(p['bowlingPoints'] as int)+(p['fielding'] as int);}
    result.sort((a,b)=>(b['total'] as int).compareTo(a['total'] as int));
    return result;
  }


  Future<void> _exportMvpBreakdownExcel() async {
    final mvp=await _buildMvpRows();
    final workbook=Excel.createExcel();workbook.rename('Sheet1','MVP Breakdown');final sheet=workbook['MVP Breakdown'];
    sheet.appendRow(['Player','Runs','Balls Faced','Wickets','Fielding Points','Batting Points','Bowling Points','Provisional MVP Total'].map((v)=>TextCellValue(v)).toList());
    for(final p in mvp){sheet.appendRow([TextCellValue(p['name']),IntCellValue(p['runs']),IntCellValue(p['balls']),IntCellValue(p['wickets']),IntCellValue(p['fielding']),IntCellValue(p['battingPoints']),IntCellValue(p['bowlingPoints']),IntCellValue(p['total'])]);}
    final bytes=workbook.save();if(bytes==null)throw Exception('Excel workbook could not be generated.');
    await _saveExcel(Uint8List.fromList(bytes),'MVP_Breakdown_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportPlayerStatsPdf() async {
    final data=await _exportPlayerStatsData();
    final batting=<List<String>>[['Player','Mat','Inn','Runs','HS','NO','Avg','SR','4s','6s','30s','50s','100s','Partnerships','Dots','Balls']];
    final bowling=<List<String>>[['Player','Mat','Inn','Overs','M','Runs','W','Best','Avg','Econ','Dots','3W','5W','Wides','NB']];
    final fielding=<List<String>>[['Player','Catches','Run Outs','Stumpings']];
    for(final p in data){
      batting.add([p['name'].toString(),p['batMatches'].length.toString(),p['batInnings'].toString(),p['runs'].toString(),p['highest'].toString(),p['notOut'].toString(),(p['battingAverage'] as double).toStringAsFixed(2),(p['strikeRate'] as double).toStringAsFixed(2),p['4s'].toString(),p['6s'].toString(),p['30s'].toString(),p['50s'].toString(),p['100s'].toString(),p['partnerships'].toString(),p['dots'].toString(),p['balls'].toString()]);
      if((p['bowlInnings'] as int)>0)bowling.add([p['name'].toString(),p['bowlMatches'].length.toString(),p['bowlInnings'].toString(),p['overs'].toString(),p['maidens'].toString(),p['runsConceded'].toString(),p['wickets'].toString(),p['bestBowling'].toString(),(p['bowlingAverage'] as double).toStringAsFixed(2),(p['economy'] as double).toStringAsFixed(2),p['dotBalls'].toString(),p['3w'].toString(),p['5w'].toString(),p['wides'].toString(),p['noBalls'].toString()]);
      if((p['catches'] as int)>0 || (p['runouts'] as int)>0 || (p['stumpings'] as int)>0)fielding.add([p['name'].toString(),p['catches'].toString(),p['runouts'].toString(),p['stumpings'].toString()]);
    }
    final doc=pw.Document();
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('Player Report • Batting Statistics')),
      pw.Text(widget.tournamentName),
      pw.TableHelper.fromTextArray(headers:batting.first,data:batting.skip(1).toList()),
      pw.SizedBox(height:16),
      pw.Header(level:1,child:pw.Text('Bowling Statistics')),
      pw.TableHelper.fromTextArray(headers:bowling.first,data:bowling.skip(1).toList()),
      pw.SizedBox(height:16),
      pw.Header(level:1,child:pw.Text('Fielding Statistics')),
      pw.TableHelper.fromTextArray(headers:fielding.first,data:fielding.skip(1).toList()),
    ]));
    await _savePdf(doc,'Player_Report_${_safeName(widget.tournamentName)}');
  }

  Future<List<Map<String,dynamic>>> _exportPlayerStatsData() async {
    final stats=<String,Map<String,dynamic>>{};
    Map<String,dynamic> ensure(String key,String name)=>stats.putIfAbsent(key,()=>{
      'name':name,'matches':<String>{},'batMatches':<String>{},'bowlMatches':<String>{},
      'batInnings':0,'runs':0,'highest':0,'notOut':0,'balls':0,'4s':0,'6s':0,'dots':0,'partnerships':0,'30s':0,'50s':0,'100s':0,
      'bowlInnings':0,'bowlBalls':0,'maidens':0,'runsConceded':0,'wickets':0,'bestWickets':0,'bestRuns':999999,'dotBalls':0,'3w':0,'5w':0,'wides':0,'noBalls':0,
      'catches':0,'runouts':0,'stumpings':0,
    });
    for(final match in _matchList){
      final matchId=match['id'].toString();
      final data=await _matchData(match);
      final playerNames=data['playerNames'] as Map<String,String>;
      for(final inning in data['innings'] as List<Map<String,dynamic>>){
        final batters=inning['batters'] as Map<String,Map<String,int>>;
        for(final entry in batters.entries){
          final row=ensure(entry.key,playerNames[entry.key]??entry.key);
          (row['matches'] as Set<String>).add(matchId);(row['batMatches'] as Set<String>).add(matchId);
          row['batInnings']+=entry.value['innings']!;
          row['runs']+=entry.value['runs']!;
          row['highest']=((row['highest'] as int)>entry.value['highest']!?(row['highest'] as int):entry.value['highest']!);
          row['notOut']+=entry.value['notOut']!;
          row['balls']+=entry.value['balls']!;
          row['4s']+=entry.value['4s']!;row['6s']+=entry.value['6s']!;row['dots']+=entry.value['dots']!;
          row['30s']+=entry.value['30s']!;row['50s']+=entry.value['50s']!;row['100s']+=entry.value['100s']!;
        }
        final bowlers=inning['bowlers'] as Map<String,Map<String,int>>;
        for(final entry in bowlers.entries){
          final row=ensure(entry.key,playerNames[entry.key]??entry.key);
          (row['matches'] as Set<String>).add(matchId);(row['bowlMatches'] as Set<String>).add(matchId);
          row['bowlInnings']+=1;row['bowlBalls']+=entry.value['balls']!;row['maidens']+=entry.value['maidens']!;
          row['runsConceded']+=entry.value['runs']!;row['wickets']+=entry.value['wickets']!;row['dotBalls']+=entry.value['dotBalls']!;
          row['3w']+=entry.value['3w']!;row['5w']+=entry.value['5w']!;row['wides']+=entry.value['wides']!;row['noBalls']+=entry.value['noBalls']!;
          final bw=entry.value['bestWickets']!,br=entry.value['bestRuns']!;
          if(bw>(row['bestWickets'] as int) || (bw==(row['bestWickets'] as int) && br<(row['bestRuns'] as int))){row['bestWickets']=bw;row['bestRuns']=br;}
        }
      }
      for(final pair in data['partnershipPlayerKeys'] as List<List<String>>){for(final key in pair){final row=ensure(key,playerNames[key]??key);(row['matches'] as Set<String>).add(matchId);row['partnerships']++;}}
      final fielding=data['fieldingCounts'] as Map<String,Map<String,int>>;
      for(final entry in fielding.entries){
        final row=ensure(entry.key,playerNames[entry.key]??entry.key);(row['matches'] as Set<String>).add(matchId);
        row['catches']+=entry.value['catches']!;row['runouts']+=entry.value['runouts']!;row['stumpings']+=entry.value['stumpings']!;
      }
    }
    final result=stats.values.toList();
    for(final row in result){
      row['matches']=(row['matches'] as Set<String>).length;
      final dismissals=(row['batInnings'] as int)-(row['notOut'] as int);
      row['battingAverage']=dismissals>0?(row['runs'] as int)/dismissals:0.0;
      row['strikeRate']=(row['balls'] as int)>0?(row['runs'] as int)*100.0/(row['balls'] as int):0.0;
      row['overs']='${(row['bowlBalls'] as int)~/6}.${(row['bowlBalls'] as int)%6}';
      row['bestBowling']=(row['bowlInnings'] as int)>0?'${row['bestWickets']}/${row['bestRuns']}':'-';
      row['bowlingAverage']=(row['wickets'] as int)>0?(row['runsConceded'] as int)/(row['wickets'] as int):0.0;
      row['economy']=(row['bowlBalls'] as int)>0?(row['runsConceded'] as int)*6.0/(row['bowlBalls'] as int):0.0;
    }
    result.sort((a,b)=>(b['runs'] as int).compareTo(a['runs'] as int));
    return result;
  }


  Future<String> _resultLabelForMatch(Map<String,dynamic> match,Map<String,dynamic> data) async {
    final status=(match['status']??'scheduled').toString();
    if(status=='abandoned')return 'No Result';
    if(status=='scheduled')return 'Upcoming';
    if(status=='live')return 'Live';
    final teamAId=match['team_a_id'].toString(),teamBId=match['team_b_id'].toString();
    final teamAName=_teamNames[teamAId]??'Team A',teamBName=_teamNames[teamBId]??'Team B';
    if(match['result_type']=='walkover'){
      final winner=match['walkover_winner_team_id']?.toString();
      return '${winner==teamAId?teamAName:teamBName} • W/O';
    }
    final totals=data['teamTotals'] as Map<String,Map<String,int>>;
    final a=totals[teamAId]??{'runs':0,'wickets':0,'balls':0};
    final b=totals[teamBId]??{'runs':0,'wickets':0,'balls':0};
    if((match['innings_per_team'] as int? ?? 1)==1){
      final corrected=await _matches.getTargetCorrection(match['id'].toString(),2);
      final second=(data['innings'] as List<Map<String,dynamic>>).where((i)=>i['innings']==2).toList();
      if(corrected!=null && second.isNotEmpty){
        final chasingId=second.first['teamId'].toString();
        final otherId=chasingId==teamAId?teamBId:teamAId;
        final chase=totals[chasingId]??{'runs':0,'wickets':0,'balls':0};
        final winnerId=chase['runs']!>=corrected?chasingId:otherId;
        if(winnerId==chasingId){
          final wicketsLeft=(match['wickets_limit'] as int? ?? 10)-chase['wickets']!;
          return '${winnerId==teamAId?teamAName:teamBName} won by $wicketsLeft wickets (corrected target)';
        }
        return '${winnerId==teamAId?teamAName:teamBName} won by ${corrected-chase['runs']!} runs (corrected target)';
      }
    }
    if (a['runs']! != b['runs']!) {
      final winnerId = a['runs']! > b['runs']! ? teamAId : teamBId;
      final winnerName=winnerId==teamAId?teamAName:teamBName;
      final battingFirst=match['batting_first_team_id']?.toString();
      final firstId=battingFirst??teamAId;
      final chasingId=firstId==teamAId?teamBId:teamAId;
      if(winnerId==chasingId){
        final wicketsLost=winnerId==teamAId?a['wickets']!:b['wickets']!;
        return '$winnerName won by ${(match['wickets_limit'] as int? ?? 10)-wicketsLost} wickets';
      }
      return '$winnerName won by ${(a['runs']!-b['runs']!).abs()} runs';
    }
    for(var round=5;;round+=2){
      final first=await _matches.getBallEvents(match['id'].toString(),round,isSuperOver:true);
      final second=await _matches.getBallEvents(match['id'].toString(),round+1,isSuperOver:true);
      if(first.isEmpty||second.isEmpty)break;
      int score(List<Map<String,dynamic>> events)=>events.fold<int>(0,(sum,e)=>sum+(e['batter_runs'] as int? ?? 0)+(e['extra_runs'] as int? ?? 0)-(e['penalty_runs'] as int? ?? 0));
      final firstRuns=score(first),secondRuns=score(second);
      if(firstRuns!=secondRuns){
        if(firstRuns>secondRuns){final winnerId=first.first['batting_team_id'].toString();return '${winnerId==teamAId?teamAName:teamBName} won in Super Over by ${firstRuns-secondRuns} runs';}
        final winnerId=second.first['batting_team_id'].toString();final secondWickets=second.where((e)=>e['is_wicket']==true).length;
        return '${winnerId==teamAId?teamAName:teamBName} won in Super Over by ${2-secondWickets} wickets';
      }
    }
    return 'Match tied';
  }

  Future<void> _exportTournamentResultsExcel() async {
    final workbook=Excel.createExcel();workbook.rename('Sheet1','Match Results');
    final sheet=workbook['Match Results'];
    sheet.appendRow(['Match','Team A','Score A','Team B','Score B','Format','Stage','Status','Result'].map((v)=>TextCellValue(v)).toList());
    for(final match in _matchList){
      final data=await _matchData(match);
      final resultLabel=await _resultLabelForMatch(match,data);
      final totals=data['teamTotals'] as Map<String,Map<String,int>>;
      final a=totals[match['team_a_id'].toString()]??{'runs':0,'wickets':0};
      final b=totals[match['team_b_id'].toString()]??{'runs':0,'wickets':0};
      sheet.appendRow([
        TextCellValue((match['match_name']??'Match').toString()),
        TextCellValue(_teamNames[match['team_a_id'].toString()]??'Team A'),TextCellValue('${a['runs']}/${a['wickets']}'),
        TextCellValue(_teamNames[match['team_b_id'].toString()]??'Team B'),TextCellValue('${b['runs']}/${b['wickets']}'),
        TextCellValue((match['match_format']??'Other').toString()),TextCellValue((match['match_stage']??'Group').toString()),TextCellValue((match['status']??'scheduled').toString()),TextCellValue(resultLabel),
      ]);
    }
    final bytes=workbook.save();if(bytes==null)throw Exception('Excel workbook could not be generated.');
    await _saveExcel(Uint8List.fromList(bytes),'Tournament_Results_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportTournamentResultsPdf() async {
    final rows=<List<String>>[['Match','Team A','Score A','Team B','Score B','Format','Stage','Status','Result']];
    for(final match in _matchList){
      final data=await _matchData(match);final resultLabel=await _resultLabelForMatch(match,data);final totals=data['teamTotals'] as Map<String,Map<String,int>>;
      final a=totals[match['team_a_id'].toString()]??{'runs':0,'wickets':0};
      final b=totals[match['team_b_id'].toString()]??{'runs':0,'wickets':0};
      rows.add([(match['match_name']??'Match').toString(),_teamNames[match['team_a_id'].toString()]??'Team A','${a['runs']}/${a['wickets']}',_teamNames[match['team_b_id'].toString()]??'Team B','${b['runs']}/${b['wickets']}',(match['match_format']??'Other').toString(),(match['match_stage']??'Group').toString(),(match['status']??'scheduled').toString(),resultLabel]);
    }
    final doc=pw.Document();doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('Tournament Results')),pw.Text(widget.tournamentName),
      pw.TableHelper.fromTextArray(headers:rows.first,data:rows.skip(1).toList()),
    ]));
    await _savePdf(doc,'Tournament_Results_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportTeamWisePdf() async {
    final table=await _buildPointsTable();
    final rows=<List<String>>[['Team','Played','Won','Lost','Tied','No Result','Points','NRR']];
    for(final r in table){rows.add([r['team'].toString(),r['played'].toString(),r['won'].toString(),r['lost'].toString(),r['tied'].toString(),r['nr'].toString(),r['points'].toString(),(r['nrr'] as double).toStringAsFixed(2)]);}
    final doc=pw.Document();doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('Team-wise Tournament Report')),pw.Text(widget.tournamentName),
      pw.TableHelper.fromTextArray(headers:rows.first,data:rows.skip(1).toList()),
    ]));
    await _savePdf(doc,'Team_Wise_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportMvpBreakdownPdf() async {
    final mvp=await _buildMvpRows();
    final rows=<List<String>>[['Player','Runs','Balls','Wickets','Fielding','Batting Pts','Bowling Pts','Provisional Total']];
    for(final p in mvp){rows.add([p['name'].toString(),p['runs'].toString(),p['balls'].toString(),p['wickets'].toString(),p['fielding'].toString(),p['battingPoints'].toString(),p['bowlingPoints'].toString(),p['total'].toString()]);}
    final doc=pw.Document();doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('Tournament MVP Breakdown')),pw.Text(widget.tournamentName),
      pw.Text('Provisional totals exclude wicket-haul bonus stacking, which is not specified in the finalized rules.'),
      pw.TableHelper.fromTextArray(headers:rows.first,data:rows.skip(1).toList()),
    ]));
    await _savePdf(doc,'MVP_Breakdown_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportTournamentPdf() async {
    final rows=<List<String>>[['Match','Team A','Score A','Team B','Score B','Status','Result']];
    for(final match in _matchList){
      final data=await _matchData(match);
      final resultLabel=await _resultLabelForMatch(match,data);
      final totals=data['teamTotals'] as Map<String,Map<String,int>>;
      final a=totals[match['team_a_id'].toString()]??{'runs':0,'wickets':0};
      final b=totals[match['team_b_id'].toString()]??{'runs':0,'wickets':0};
      rows.add([(match['match_name']??'Match').toString(),_teamNames[match['team_a_id'].toString()]??'Team A','${a['runs']}/${a['wickets']}',_teamNames[match['team_b_id'].toString()]??'Team B','${b['runs']}/${b['wickets']}',(match['status']??'scheduled').toString(),resultLabel]);
    }
    final points=await _buildPointsTable();
    final pointsRows=<List<String>>[['Rank','Team','Played','Won','Lost','Tied','NR','Points','NRR']];
    for(final row in points){pointsRows.add([row['rank'].toString(),row['team'].toString(),row['played'].toString(),row['won'].toString(),row['lost'].toString(),row['tied'].toString(),row['nr'].toString(),row['points'].toString(),(row['nrr'] as double).toStringAsFixed(2)]);}
    final doc=pw.Document();
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('Complete Tournament Report')),
      pw.Text(widget.tournamentName,style:pw.TextStyle(fontSize:14,fontWeight:pw.FontWeight.bold)),
      pw.SizedBox(height:12),
      pw.Header(level:1,child:pw.Text('Match Results')),
      pw.TableHelper.fromTextArray(headers:rows.first,data:rows.skip(1).toList()),
      pw.SizedBox(height:16),
      pw.Header(level:1,child:pw.Text('Points Table')),
      pw.TableHelper.fromTextArray(headers:pointsRows.first,data:pointsRows.skip(1).toList()),
    ]));
    await _savePdf(doc,'Tournament_Report_${_safeName(widget.tournamentName)}');
  }

  Future<void> _exportPlayerStatsExcel() async {
    final stats=await _exportPlayerStatsData();
    final workbook=Excel.createExcel();workbook.rename('Sheet1','Overview');
    final overview=workbook['Overview'];
    overview.appendRow(['Player','Matches','Batting Runs','Bowling Wickets','Catches','Run Outs','Stumpings'].map((v)=>TextCellValue(v)).toList());
    for(final p in stats){overview.appendRow([TextCellValue(p['name']),IntCellValue(p['matches']),IntCellValue(p['runs']),IntCellValue(p['wickets']),IntCellValue(p['catches']),IntCellValue(p['runouts']),IntCellValue(p['stumpings'])]);}

    final batting=workbook['Batting'];
    batting.appendRow(['Player','Matches','Innings','Runs','Highest Score','Not Out','Average','Strike Rate','4s','6s','30s','50s','100s','Partnerships','Dots','Balls Faced'].map((v)=>TextCellValue(v)).toList());
    for(final p in stats.where((p)=>(p['batInnings'] as int)>0)){
      batting.appendRow([TextCellValue(p['name']),IntCellValue(p['batMatches'].length),IntCellValue(p['batInnings']),IntCellValue(p['runs']),IntCellValue(p['highest']),IntCellValue(p['notOut']),TextCellValue((p['battingAverage'] as double).toStringAsFixed(2)),TextCellValue((p['strikeRate'] as double).toStringAsFixed(2)),IntCellValue(p['4s']),IntCellValue(p['6s']),IntCellValue(p['30s']),IntCellValue(p['50s']),IntCellValue(p['100s']),IntCellValue(p['partnerships']),IntCellValue(p['dots']),IntCellValue(p['balls'])]);
    }

    final bowling=workbook['Bowling'];
    bowling.appendRow(['Player','Matches','Innings','Overs','Maidens','Runs Conceded','Wickets','Best Bowling','Average','Economy','Dot Balls','3W','5W','Wides','No Balls'].map((v)=>TextCellValue(v)).toList());
    for(final p in stats.where((p)=>(p['bowlInnings'] as int)>0)){
      bowling.appendRow([TextCellValue(p['name']),IntCellValue(p['bowlMatches'].length),IntCellValue(p['bowlInnings']),TextCellValue(p['overs']),IntCellValue(p['maidens']),IntCellValue(p['runsConceded']),IntCellValue(p['wickets']),TextCellValue(p['bestBowling']),TextCellValue((p['bowlingAverage'] as double).toStringAsFixed(2)),TextCellValue((p['economy'] as double).toStringAsFixed(2)),IntCellValue(p['dotBalls']),IntCellValue(p['3w']),IntCellValue(p['5w']),IntCellValue(p['wides']),IntCellValue(p['noBalls'])]);
    }

    final fielding=workbook['Fielding'];
    fielding.appendRow(['Player','Catches','Run Outs','Stumpings'].map((v)=>TextCellValue(v)).toList());
    for(final p in stats.where((p)=>(p['catches'] as int)>0||(p['runouts'] as int)>0||(p['stumpings'] as int)>0)){
      fielding.appendRow([TextCellValue(p['name']),IntCellValue(p['catches']),IntCellValue(p['runouts']),IntCellValue(p['stumpings'])]);
    }
    final bytes=workbook.save();if(bytes==null)throw Exception('Excel workbook could not be generated.');
    await _saveExcel(Uint8List.fromList(bytes),'Player_Stats_${_safeName(widget.tournamentName)}');
  }

  Future<void> _savePdf(pw.Document doc,String name) async {
    final bytes=await doc.save();
    try {
      await FileSaver.instance.saveToDownloads(name:name,bytes:bytes,fileExtension:'pdf',mimeType:MimeType.pdf,subfolder:'Sixer');
    } on UnsupportedError {
      await Printing.sharePdf(bytes:bytes,filename:'$name.pdf');
    }
  }

  Future<void> _saveExcel(Uint8List bytes,String name) async {
    await FileSaver.instance.saveToDownloads(name:name,bytes:bytes,fileExtension:'xlsx',mimeType:MimeType.microsoftExcel,subfolder:'Sixer');
  }

  String _safeName(String value)=>value.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'),'_');

  Future<void> _run(Future<void> Function() action,String success) async {
    if(_busy)return;
    setState(()=>_busy=true);
    try{await action();if(mounted)_message(success,good:true);}
    catch(e){if(mounted)_message('Export failed: $e');}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  void _message(String message,{bool good=false}) {
    if(!mounted)return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message),backgroundColor:good?Colors.green:Colors.red));
  }

  Widget _exportButton(String label,IconData icon,Future<void> Function() action,{bool matchRequired=false}) {
    return SizedBox(width:250,child:OutlinedButton.icon(
      onPressed:_busy || (matchRequired && _selectedMatchId==null)?null:()=>_run(action,'Report saved to Downloads.'),
      icon:Icon(icon),label:Text(label),style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:14)),
    ));
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xFFF4F6FA),
    appBar:AppBar(title:const Text('Tournament Reports'),backgroundColor:const Color(0xFF087F5B),foregroundColor:Colors.white,actions:[IconButton(icon:const Icon(Icons.refresh),onPressed:_load)]),
    body:_loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
      Text(widget.tournamentName,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
      const SizedBox(height:12),
      Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Match Reports',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(value:_selectedMatchId,decoration:const InputDecoration(labelText:'Select Match',border:OutlineInputBorder()),
          items:_matchList.map((m)=>DropdownMenuItem(value:m['id'].toString(),child:Text('${m['match_name']??'Match'} • ${_teamNames[m['team_a_id'].toString()]??'Team A'} vs ${_teamNames[m['team_b_id'].toString()]??'Team B'}'))).toList(),
          onChanged:(v)=>setState(()=>_selectedMatchId=v)),
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          _exportButton('Scorecard PDF',Icons.picture_as_pdf,()=>_exportMatchPdf('Match Scorecard'),matchRequired:true),
          _exportButton('Match Summary PDF',Icons.summarize,()=>_exportMatchPdf('Match Summary'),matchRequired:true),
          _exportButton('Match Result PDF',Icons.emoji_events,()=>_exportMatchPdf('Match Result'),matchRequired:true),
          _exportButton('Full Match Stats Excel',Icons.table_chart,()=>_exportMatchExcel('Full Match Statistics'),matchRequired:true),
          _exportButton('Full Match Stats PDF',Icons.picture_as_pdf,()=>_exportMatchPdf('Full Match Statistics'),matchRequired:true),
          _exportButton('Partnerships Excel',Icons.handshake,()=>_exportMatchExcel('Partnerships'),matchRequired:true),
          _exportButton('Partnerships PDF',Icons.picture_as_pdf,_exportPartnershipsPdf,matchRequired:true),
        ]),
      ]))),
      const SizedBox(height:12),
      Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Tournament Reports',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          _exportButton('Complete Tournament Report PDF',Icons.description,_exportTournamentPdf),
          _exportButton('Tournament Results Excel',Icons.table_chart,_exportTournamentResultsExcel),
          _exportButton('Tournament Results PDF',Icons.picture_as_pdf,_exportTournamentResultsPdf),
          _exportButton('Points Table PDF',Icons.picture_as_pdf,_exportPointsTablePdf),
          _exportButton('Points Table Excel',Icons.table_chart,_exportPointsTableExcel),
          _exportButton('Player Stats Excel',Icons.person_search,_exportPlayerStatsExcel),
          _exportButton('Player Report PDF',Icons.picture_as_pdf,_exportPlayerStatsPdf),
          _exportButton('Fixtures Schedule PDF',Icons.calendar_month,_exportFixturesPdf),
          _exportButton('Team-wise Excel',Icons.groups,_exportTeamWiseExcel),
          _exportButton('Team-wise PDF',Icons.picture_as_pdf,_exportTeamWisePdf),
          _exportButton('Tournament MVP Breakdown Excel',Icons.emoji_events,_exportMvpBreakdownExcel),
          _exportButton('Tournament MVP Breakdown PDF',Icons.picture_as_pdf,_exportMvpBreakdownPdf),
        ]),
      ]))),
      const SizedBox(height:12),
      Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Tournament MVP Leaderboard',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        if(_mvpFuture==null)const Text('MVP points are being prepared.')
        else FutureBuilder<List<Map<String,dynamic>>>(future:_mvpFuture,builder:(context,snapshot){
          if(snapshot.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
          if(snapshot.hasError)return Text('Unable to load MVP leaderboard: ${snapshot.error}');
          final players=snapshot.data??[];
          if(players.isEmpty)return const Text('No player MVP points have been recorded yet.');
          return Column(children:[
            for(var i=0;i<players.length;i++)...[
              ListTile(
                dense:true,
                leading:CircleAvatar(child:Text((i+1).toString())),
                title:Text(players[i]['name'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
                subtitle:Text('Batting ${players[i]['battingPoints']} • Bowling ${players[i]['bowlingPoints']} • Fielding ${players[i]['fielding']}'),
                trailing:Text(players[i]['total'].toString(),style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
              ),
              if(i<players.length-1)const Divider(height:1),
            ],
          ]);
        }),
        const SizedBox(height:6),
        const Text('Provisional points exclude wicket-haul bonuses until their stacking rule is finalized.',style:TextStyle(fontSize:12,color:Colors.grey)),
      ]))),
      const SizedBox(height:12),
      const Text('Note: MVP breakdown is provisional; the bowling wicket-haul bonus stacking policy remains unspecified in the finalized project log.',style:TextStyle(color:Colors.grey,fontSize:12)),
    ]),
  );
}
