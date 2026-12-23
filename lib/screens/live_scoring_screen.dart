import 'package:flutter/material.dart';
import '../services/supabase_match_service.dart';
import '../services/supabase_player_service.dart';

class LiveScoringScreen extends StatefulWidget {
  final String matchId;
  final String teamAId;
  final String teamBId;
  final String teamAName;
  final String teamBName;
  final int oversLimit;
  final int inningsPerTeam;
  final String matchFormat;
  final int wicketsLimit;
  final bool superBallEnabled;
  final bool outPenaltyEnabled;
  final bool initialTeamABatting;
  final int initialInnings;
  final bool initialIsSuperOver;
  final String? superOverFirstBattingTeamId;
  final bool initialInningsCompleted;

  const LiveScoringScreen({
    super.key,
    required this.matchId,
    required this.teamAId,
    required this.teamBId,
    required this.teamAName,
    required this.teamBName,
    required this.oversLimit,
    required this.inningsPerTeam,
    this.matchFormat = 'Other',
    this.wicketsLimit = 10,
    required this.superBallEnabled,
    required this.outPenaltyEnabled,
    this.initialTeamABatting = true,
    this.initialInnings = 1,
    this.initialIsSuperOver = false,
    this.superOverFirstBattingTeamId,
    this.initialInningsCompleted = false,
  });

  @override
  State<LiveScoringScreen> createState() => _LiveScoringScreenState();
}

class _LiveScoringScreenState extends State<LiveScoringScreen> {
  final _service = SupabaseMatchService();
  final _playerService = SupabasePlayerService();
  final _striker = TextEditingController();
  final _nonStriker = TextEditingController();
  final _bowler = TextEditingController();
  List<Map<String, dynamic>> _teamASquad = [];
  List<Map<String, dynamic>> _teamBSquad = [];
  List<String> _teamARecentIds=[];
  List<String> _teamBRecentIds=[];
  String? _strikerPlayerId;
  String? _nonStrikerPlayerId;
  String? _bowlerPlayerId;
  String? _lastOverBowlerPlayerId;
  bool _lineupReady = false;
  bool _replacementPending = false;
  String? _replacementBatterEditableId;
  int? _targetRuns;
  List<Map<String, dynamic>> _events = [];
  int _innings = 1;
  bool _teamABatting = true;
  late int _oversLimit;
  late int _wicketsLimit;
  late String _matchFormat;
  bool _superBall = false;
  bool _isSuperOver = false;
  String? _superOverFirstBattingTeamId;
  bool _currentInningsCompleted=false;
  String? _lastRecordedEventId;
  int _matchEventCount=0;
  int _ballStripPage = 0;
  final ScrollController _ballStripScrollController = ScrollController();
  bool _busy = false;
  bool _showLegByeMenu = false;
  bool _showByeMenu = false;
  bool _showWideMenu = false;
  bool _showNoBallMenu = false;
  bool _showOutMenu = false;
  bool _showMoreOutMenu = false;
  String? _outSubmenuLabel;
  String? _outDismissedBatterId;
  String? _outFielderId;
  bool _outWideDelivery = false;
  bool _stumpDeliveryChosen = false;
  int _noBallScoreRuns = 1;
  int _noBallLegByeRuns = 1;
  int _noBallByeRuns = 1;
  bool _showRunsWithBallMenu = false;
  bool _showRunsWithoutBallMenu = false;
  bool _runsWithBallAdd = true;

  void _scrollBallStripToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_ballStripScrollController.hasClients) return;
      final position = _ballStripScrollController.position;
      _ballStripScrollController.animateTo(
        position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }
  String _selectedScoringSection = 'Scoring';
  final List<String> _scoringSections = ['Scoring', 'Scorecard'];
  bool _scorecardTeamASelected = true;
  List<Map<String,dynamic>> _scorecardEvents = [];
  void _changeScoringSection(int direction) { final i = _scoringSections.indexOf(_selectedScoringSection); final next = (i + direction).clamp(0, _scoringSections.length - 1); setState(() => _selectedScoringSection = _scoringSections[next]); }

  int get _effectiveOversLimit => _isSuperOver ? 1 : _oversLimit;
  int get _maxWickets => _isSuperOver ? 2 : _wicketsLimit;

  String get _battingId => _teamABatting ? widget.teamAId : widget.teamBId;
  String get _bowlingId => _teamABatting ? widget.teamBId : widget.teamAId;
  String get _battingName => _teamABatting ? widget.teamAName : widget.teamBName;

  int get _total => _events.fold<int>(0, (sum, e) =>
      sum + (e['batter_runs'] as int? ?? 0) + (e['extra_runs'] as int? ?? 0) -
      (e['penalty_runs'] as int? ?? 0));

  int get _wickets => _events.where((e) => e['is_wicket'] == true).length;

  int get _legalBalls => _events.where((e) => e['counts_as_legal_ball'] == true).length;

  String get _oversText => '${_legalBalls ~/ 6}.${_legalBalls % 6}';
  String get _partnershipText {
    var start = 0;
    for (var i = _events.length - 1; i >= 0; i--) {
      if (_events[i]['is_wicket'] == true) { start = i + 1; break; }
    }
    final partnershipEvents = _events.skip(start);
    final runs = partnershipEvents.where((e) => !((e['note'] ?? '').toString().startsWith('manual_no_ball_'))).fold<int>(0, (sum, e) =>
      sum + (e['batter_runs'] as int? ?? 0) + (e['extra_runs'] as int? ?? 0) - (e['penalty_runs'] as int? ?? 0));
    final balls = partnershipEvents.where((e) => e['counts_as_legal_ball'] == true).length;
    return '$runs($balls)';
  }

  Map<String, Map<String, int>> get _batterStats {
    final stats = <String, Map<String, int>>{};
    for (final event in _events) {
      final name = (event['striker_name'] ?? 'Unknown batter').toString();
      final row = stats.putIfAbsent(name, () => {'runs': 0, 'balls': 0, 'fours': 0, 'sixes': 0});
      final note = (event['note'] ?? '').toString();
      if (note == 'boundary_4') row['fours'] = row['fours']! + 1;
      if (note == 'boundary_6') row['sixes'] = row['sixes']! + 1;
      if (!note.startsWith('manual_no_ball_')) row['runs'] = row['runs']! + (event['batter_runs'] as int? ?? 0);
      if (!note.startsWith('manual_no_ball_') && !note.startsWith('retired_hurt_') && note != 'retired_out' && note != 'timed_out' && event['extra_type'] != 'wide' && event['wicket_type'] != 'retired' && event['wicket_type'] != 'retired_out') row['balls'] = row['balls']! + 1;
    }
    return stats;
  }

  Map<String, Map<String, int>> get _bowlerStats {
    final stats = <String, Map<String, int>>{};
    for (final event in _events) {
      final name = (event['bowler_name'] ?? 'Unknown bowler').toString();
      final row = stats.putIfAbsent(name, () => {'runs': 0, 'balls': 0, 'wickets': 0});
      final type = event['extra_type']?.toString() ?? 'none';
      final note = (event['note'] ?? '').toString();
      var conceded = note.startsWith('manual_no_ball_') ? 0 : (event['batter_runs'] as int? ?? 0);
      if (note.startsWith('nb_bye:') || note.startsWith('nb_leg_bye:')) {
        conceded += 1;
      } else if (!['bye', 'leg_bye'].contains(type)) {
        conceded += event['extra_runs'] as int? ?? 0;
      }
      row['runs'] = row['runs']! + conceded;
      if (!note.startsWith('manual_no_ball_') && event['counts_as_legal_ball'] == true) row['balls'] = row['balls']! + 1;
      // Bowler is credited only for bowled, caught, LBW, stumped, and hit-wicket dismissals.
      const creditedWicketTypes = {'bowled', 'caught', 'lbw', 'stumped', 'hit_wicket', 'one_hand_one_bounce'};
      if (event['is_wicket'] == true && creditedWicketTypes.contains(event['wicket_type'])) {
        row['wickets'] = row['wickets']! + 1;
      }
    }
    return stats;
  }


  void _restoreLegacyActivePlayers(List<Map<String,dynamic>> events) {
    if(events.isEmpty)return;
    final last=events.last;
    _striker.text=(last['striker_name']??'').toString();_strikerPlayerId=last['striker_player_id']?.toString();
    _nonStriker.text=(last['non_striker_name']??'').toString();_nonStrikerPlayerId=last['non_striker_player_id']?.toString();
    _bowler.text=(last['bowler_name']??'').toString();_bowlerPlayerId=last['bowler_player_id']?.toString();
    final note=(last['note']??'').toString(),wicketType=(last['wicket_type']??'').toString();
    final nonDelivery=['manual_add_runs','manual_penalty','retired_hurt_batter','retired_hurt_bowler'].contains(note)||note.startsWith('manual_ball_')||note.startsWith('manual_no_ball_')||wicketType=='retired'||wicketType=='timed_out';
    if(!nonDelivery){
      final isSuperBall=last['is_super_ball']==true;
      final batterRuns=last['batter_runs'] as int? ?? 0,extraRuns=last['extra_runs'] as int? ?? 0;
      final rawRuns=isSuperBall?batterRuns~/2:batterRuns;
      final rawExtras=isSuperBall?extraRuns~/2:extraRuns;
      final extraType=(last['extra_type']??'none').toString();
      final isNoBallBye=note.startsWith('nb_bye:')||note.startsWith('nb_leg_bye:');
      final physicalExtras=(extraType=='wide'||extraType=='no_ball'||isNoBallBye)?(rawExtras>0?rawExtras-1:0):rawExtras;
      final physicalRuns=rawRuns+physicalExtras;
      final legalCount=events.where((e)=>e['counts_as_legal_ball']==true).length;
      final legal=last['counts_as_legal_ball']==true;
      final rotateRuns=physicalRuns.isOdd,rotateOver=legal&&legalCount>0&&legalCount%6==0;
      if(rotateRuns!=rotateOver){
        final oldName=_striker.text;_striker.text=_nonStriker.text;_nonStriker.text=oldName;
        final oldId=_strikerPlayerId;_strikerPlayerId=_nonStrikerPlayerId;_nonStrikerPlayerId=oldId;
      }
    }
    _lineupReady=_strikerPlayerId!=null&&_nonStrikerPlayerId!=null&&_bowlerPlayerId!=null&&_striker.text.isNotEmpty&&_nonStriker.text.isNotEmpty&&_bowler.text.isNotEmpty;
  }

  Future<void> _prepareLineup() async {
    try {
      final squads=await Future.wait([_playerService.getTeamSquad(widget.teamAId),_playerService.getTeamSquad(widget.teamBId)]);
      List<String> recentA=[],recentB=[];
      try{
        final recent=await Future.wait([_playerService.getRecentlyUsedPlayersForTeam(widget.teamAId,limit:20),_playerService.getRecentlyUsedPlayersForTeam(widget.teamBId,limit:20)]);
        recentA=recent[0].map((p)=>p['id'].toString()).toList();recentB=recent[1].map((p)=>p['id'].toString()).toList();
      }catch(_){recentA=[];recentB=[];}
      if(!mounted)return;
      setState(() {_teamASquad=squads[0];_teamBSquad=squads[1];_teamARecentIds=recentA;_teamBRecentIds=recentB;});
      await _load();
      if(!mounted)return;
      _matchEventCount=(await _service.getAllBallEvents(widget.matchId)).length;
      if(_innings==2&&!_isSuperOver)await _refreshTarget();
      final matchInfo=await _service.getMatch(widget.matchId);
      _currentInningsCompleted=matchInfo['current_innings_completed']==true;
      final strikerId=matchInfo['current_striker_player_id']?.toString();
      final nonStrikerId=matchInfo['current_non_striker_player_id']?.toString();
      final bowlerId=matchInfo['current_bowler_player_id']?.toString();
      final strikerName=(matchInfo['current_striker_name']??'').toString();
      final nonStrikerName=(matchInfo['current_non_striker_name']??'').toString();
      final bowlerName=(matchInfo['current_bowler_name']??'').toString();
      final hasPersistedPlayers=strikerId!=null&&nonStrikerId!=null&&bowlerId!=null&&strikerName.isNotEmpty&&nonStrikerName.isNotEmpty&&bowlerName.isNotEmpty;
      if(hasPersistedPlayers){
        setState(() {
          _striker.text=strikerName;_strikerPlayerId=strikerId;
          _nonStriker.text=nonStrikerName;_nonStrikerPlayerId=nonStrikerId;
          _bowler.text=bowlerName;_bowlerPlayerId=bowlerId;
          _lineupReady=true;
        });
      }else if(_events.isEmpty){
        final savedLineup=await _service.getInningsLineup(widget.matchId,_innings,isSuperOver:_isSuperOver);
        final savedStrikerId=savedLineup?['striker_player_id']?.toString(),savedNonStrikerId=savedLineup?['non_striker_player_id']?.toString(),savedBowlerId=savedLineup?['bowler_player_id']?.toString();
        final savedStrikerName=(savedLineup?['striker_name']??'').toString(),savedNonStrikerName=(savedLineup?['non_striker_name']??'').toString(),savedBowlerName=(savedLineup?['bowler_name']??'').toString();
        final hasSavedLineup=savedStrikerId!=null&&savedNonStrikerId!=null&&savedBowlerId!=null&&savedStrikerName.isNotEmpty&&savedNonStrikerName.isNotEmpty&&savedBowlerName.isNotEmpty;
        setState(() {
          if(hasSavedLineup){
            _striker.text=savedStrikerName;_strikerPlayerId=savedStrikerId;
            _nonStriker.text=savedNonStrikerName;_nonStrikerPlayerId=savedNonStrikerId;
            _bowler.text=savedBowlerName;_bowlerPlayerId=savedBowlerId;_lineupReady=true;
          }else{
            _striker.clear();_nonStriker.clear();_bowler.clear();_strikerPlayerId=null;_nonStrikerPlayerId=null;_bowlerPlayerId=null;_lineupReady=false;
          }
          _replacementPending=false;
        });
        if(hasSavedLineup){await _persistCurrentPlayers(saveAsOpening:true);}else{await _chooseOpeningLineup();}
      }else{
        setState(()=>_restoreLegacyActivePlayers(_events));
      }
      _lastRecordedEventId=_events.isEmpty?null:_events.last['id']?.toString();
      if(_events.isNotEmpty){try{await _persistCurrentPlayers(eventId:_lastRecordedEventId);}catch(e){_show('Could not refresh current player state: $e');}}
      if(!mounted||_events.isEmpty)return;
      final last=_events.last;
      final dismissedId=last['dismissed_batter_player_id']?.toString();
      if(last['is_wicket']==true&&_wickets<_maxWickets&&dismissedId!=null&&(_strikerPlayerId==dismissedId||_nonStrikerPlayerId==dismissedId)){
        setState(()=>_replacementPending=true);
        await _selectReplacementForDismissal(last);
      }else if(last['note']=='retired_hurt_batter'&&dismissedId!=null&&(_strikerPlayerId==dismissedId||_nonStrikerPlayerId==dismissedId)){
        setState(()=>_replacementPending=true);
        await _selectReplacementForDismissal(last);
      }else if(last['note']=='retired_hurt_bowler'&&last['bowler_player_id']?.toString()==_bowlerPlayerId){
        await _selectReplacementBowlerForRetiredHurt(last);
      }
    }catch(e){_show('Unable to load team squads: $e');}
  }


  Future<void> _refreshTarget() async {
    if(_isSuperOver || _innings!=2)return;
    final first=await _service.getBallEvents(widget.matchId,1,isSuperOver:false);
    final firstRuns=first.fold<int>(0,(sum,e)=>sum+(e['batter_runs'] as int? ?? 0)+(e['extra_runs'] as int? ?? 0)-(e['penalty_runs'] as int? ?? 0));
    final correction=await _service.getTargetCorrection(widget.matchId,2);
    if(mounted)setState(()=>_targetRuns=correction??firstRuns+1);
  }

  Future<void> _changeTarget() async {
    if(_innings!=2 || _isSuperOver){_show('Change Target is available only in the second innings.');return;}
    if(_targetRuns==null)await _refreshTarget();
    final controller=TextEditingController(text:(_targetRuns??1).toString());
    final target=await showDialog<int>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Change Target'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Current target: '+(_targetRuns?.toString()??'Not set')),
        const SizedBox(height:8),
        TextField(controller:controller,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'New Target (numeric)')),
        const SizedBox(height:8),
        const Text('Reason will be saved automatically as “Old Scoring Mistake”.',style:TextStyle(color:Colors.grey,fontSize:12)),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,null),child:const Text('Cancel')),FilledButton(onPressed:(){
        final value=int.tryParse(controller.text.trim());
        if(value==null||value<1){ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Target must be a positive number.')));}
        else Navigator.pop(ctx,value);
      },child:const Text('Save Target'))],
    ));
    controller.dispose();
    if(target==null||!mounted)return;
    try{
      await _service.saveTargetCorrection(widget.matchId,2,target);
      setState(()=>_targetRuns=target);
      _show('Target corrected. Reason: Old Scoring Mistake.',good:true);
    }catch(e){_show('Could not change target: $e');}
  }

  Future<String?> _pickSquadPlayer(List<Map<String,dynamic>> squad,{required String title,Set<String> excludedIds=const {},Set<String> disabledIds=const {},List<String> recentIds=const []}) async {
    final available=squad.where((p)=>!excludedIds.contains(p['id'].toString())).toList();
    if(available.isEmpty){_show('No eligible player is available.');return null;}
    final search=TextEditingController();
    final selected=await showDialog<String>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState){
      final query=search.text.trim().toLowerCase();
      final filtered=available.where((p)=>(p['player_name']??'').toString().toLowerCase().contains(query)).toList()
        ..sort((a,b){
          final ai=recentIds.indexOf(a['id'].toString()),bi=recentIds.indexOf(b['id'].toString());
          if(ai>=0&&bi>=0)return ai.compareTo(bi);
          if(ai>=0)return -1;if(bi>=0)return 1;
          return (a['player_name']??'').toString().compareTo((b['player_name']??'').toString());
        });
      return AlertDialog(
        title:Text(title),
        content:SizedBox(width:440,height:420,child:Column(children:[
          TextField(controller:search,autofocus:true,decoration:const InputDecoration(labelText:'Search players',prefixIcon:Icon(Icons.search),border:OutlineInputBorder()),onChanged:(_)=>setDialogState((){})),
          const SizedBox(height:8),
          Expanded(child:filtered.isEmpty?const Center(child:Text('No matching players.')):ListView.builder(itemCount:filtered.length,itemBuilder:(ctx,index){
            final player=filtered[index],id=player['id'].toString(),isRecent=recentIds.contains(id),isDisabled=disabledIds.contains(id);
            final subtitle=[player['player_role'],player['batting_style'],player['bowling_style']].where((v)=>v!=null&&v.toString().isNotEmpty).join(' • ');
            return ListTile(enabled:!isDisabled,leading:CircleAvatar(backgroundColor:isDisabled?Colors.grey.shade300:null,child:Icon(isDisabled?Icons.block:(isRecent?Icons.history:Icons.person),color:isDisabled?Colors.grey: null)),title:Text(player['player_name'].toString(),style:isDisabled?TextStyle(color:Colors.grey.shade600,decoration:TextDecoration.lineThrough):null),subtitle:isDisabled?const Text('Bowled the previous over • Not available',style:TextStyle(color:Colors.grey)):subtitle.isEmpty?null:Text(subtitle),trailing:isDisabled?const Text('DISABLED',style:TextStyle(color:Colors.grey,fontSize:11,fontWeight:FontWeight.bold)):isRecent?const Text('Recent',style:TextStyle(color:Color(0xFF087F5B),fontSize:12)):null,onTap:isDisabled?null:()=>Navigator.pop(dialogContext,id));
          })),
        ])),
        actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,null),child:const Text('Cancel'))],
      );
    }));
    search.dispose();
    return selected;
  }

  Future<void> _chooseOpeningLineup() async {
    final battingSquad=_teamABatting?_teamASquad:_teamBSquad;
    final bowlingSquad=_teamABatting?_teamBSquad:_teamASquad;
    final battingRecent=_teamABatting?_teamARecentIds:_teamBRecentIds;
    final bowlingRecent=_teamABatting?_teamBRecentIds:_teamARecentIds;
    if(battingSquad.length<2 || bowlingSquad.isEmpty){
      _show('Squad selection is required. Add at least 2 players to the batting team and 1 player to the bowling team in Manage Teams > Squad, then open scoring again.');
      if(mounted)Navigator.pop(context);return;
    }
    String? strikerId=battingSquad[0]['id'].toString();
    String? nonStrikerId=battingSquad[1]['id'].toString();
    String? bowlerId=bowlingSquad[0]['id'].toString();
    final selected=await showDialog<bool>(context:context,barrierDismissible:false,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
      title:const Text('Select Opening Players'),
      content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Batting: $_battingName',style:const TextStyle(fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        OutlinedButton.icon(
          icon:const Icon(Icons.person_search),
          label:Text('Opening Batsman 1 *\n${battingSquad.firstWhere((p)=>p['id'].toString()==strikerId)['player_name']}'),
          onPressed:() async {final id=await _pickSquadPlayer(battingSquad,title:'Opening Batsman 1',excludedIds:{if(nonStrikerId!=null)nonStrikerId!},recentIds:battingRecent);if(id!=null)setDialogState(()=>strikerId=id);},
        ),
        OutlinedButton.icon(
          icon:const Icon(Icons.person_search),
          label:Text('Opening Batsman 2 *\n${battingSquad.firstWhere((p)=>p['id'].toString()==nonStrikerId)['player_name']}'),
          onPressed:() async {final id=await _pickSquadPlayer(battingSquad,title:'Opening Batsman 2',excludedIds:{if(strikerId!=null)strikerId!},recentIds:battingRecent);if(id!=null)setDialogState(()=>nonStrikerId=id);},
        ),
        const SizedBox(height:8),
        Text('Bowling: ${_teamABatting?widget.teamBName:widget.teamAName}',style:const TextStyle(fontWeight:FontWeight.bold)),
        OutlinedButton.icon(
          icon:const Icon(Icons.sports_cricket),
          label:Text('Opening Bowler *\n${bowlingSquad.firstWhere((p)=>p['id'].toString()==bowlerId)['player_name']}'),
          onPressed:() async {final id=await _pickSquadPlayer(bowlingSquad,title:'Opening Bowler',recentIds:bowlingRecent);if(id!=null)setDialogState(()=>bowlerId=id);},
        ),
      ])),
      actions:[FilledButton(onPressed:strikerId!=null&&nonStrikerId!=null&&bowlerId!=null&&strikerId!=nonStrikerId?()=>Navigator.pop(ctx,true):null,child:const Text('Start Scoring'))],
    )));
    if(selected!=true||!mounted)return;
    final striker=battingSquad.firstWhere((p)=>p['id'].toString()==strikerId);
    final nonStriker=battingSquad.firstWhere((p)=>p['id'].toString()==nonStrikerId);
    final bowler=bowlingSquad.firstWhere((p)=>p['id'].toString()==bowlerId);
    setState(() {
      _striker.text=striker['player_name'].toString();_strikerPlayerId=strikerId;
      _nonStriker.text=nonStriker['player_name'].toString();_nonStrikerPlayerId=nonStrikerId;
      _bowler.text=bowler['player_name'].toString();_bowlerPlayerId=bowlerId;
      _lineupReady=true;_replacementPending=false;
    });
    try{await _persistCurrentPlayers(saveAsOpening:true);}catch(e){_show('Could not save opening lineup: $e');if(mounted)setState(()=>_lineupReady=false);}
  }

  bool get _canChangeBowlerBeforeFirstBall =>
      !_busy &&
      !_currentInningsCompleted &&
      _legalBalls % 6 == 0 &&
      (_events.isEmpty || _events.last['counts_as_legal_ball'] == true);

  Future<void> _changeBowlerBeforeFirstBall() async {
    if (!_canChangeBowlerBeforeFirstBall) {
      _show('Bowler can only be changed before the first ball of an over.');
      return;
    }
    await _selectBowler(excludeLastOverBowler: true);
  }

  Future<void> _selectBowler({bool requireDifferentFromPrevious = false, bool excludeLastOverBowler = false}) async {
    final bowlingSquad=_teamABatting?_teamBSquad:_teamASquad;
    if(bowlingSquad.isEmpty){_show('The bowling team has no squad players configured.');return;}
    final recentIds=_teamABatting?_teamBRecentIds:_teamARecentIds;
    final previousBowlerId=_bowlerPlayerId;
    final excludedIds=<String>{
      if(requireDifferentFromPrevious&&previousBowlerId!=null) previousBowlerId,
      if(excludeLastOverBowler&&_lastOverBowlerPlayerId!=null) _lastOverBowlerPlayerId!,
    };
    final chosenId=await _pickSquadPlayer(bowlingSquad,
        title:requireDifferentFromPrevious?'Select Bowler for Next Over':'Select Bowler',
        disabledIds:excludedIds,
        recentIds:recentIds);
    if(chosenId==null||excludedIds.contains(chosenId)||!mounted){
      if(requireDifferentFromPrevious&&mounted)_show('Select a different bowler to continue the next over.');
      return;
    }
    final player=bowlingSquad.firstWhere((p)=>p['id'].toString()==chosenId);
    setState(() {_bowlerPlayerId=chosenId;_bowler.text=player['player_name'].toString();});
    try{await _persistCurrentPlayers();}catch(e){_show('Could not save bowler selection: $e');}
  }


  Future<void> _selectReplacementForDismissal(Map<String,dynamic> event) async {
    final dismissedId=event['dismissed_batter_player_id']?.toString();
    final dismissedName=(event['dismissed_batter_name']??'').toString();
    if(dismissedId==null||dismissedId.isEmpty){_show('Choose the dismissed batter and replacement before continuing scoring.');return;}
    final battingSquad=_teamABatting?_teamASquad:_teamBSquad;
    final alreadyDismissed=_events.where((e)=>e['is_wicket']==true).map((e)=>e['dismissed_batter_player_id']?.toString()).whereType<String>().toSet();
    final currentIds={_strikerPlayerId,_nonStrikerPlayerId};
    final available=battingSquad.where((p){final id=p['id'].toString();return !alreadyDismissed.contains(id)&&!currentIds.contains(id);}).toList();
    if(available.isEmpty){_show('No eligible replacement remains in this squad. Add the remaining players to the team squad.');return;}
    final recentIds=_teamABatting?_teamARecentIds:_teamBRecentIds;
    final chosenId=await _pickSquadPlayer(available,title:'Select New Batsman • replacing $dismissedName',recentIds:recentIds);
    if(!mounted)return;
    if(chosenId==null){
      // If the scorer cancels, hide the dismissed batter from the active scoring
      // display but keep the replacement lock. The dialog can be reopened by
      // pressing a scoring control, which will only resume selection.
      setState(() {
        if(_strikerPlayerId==dismissedId){_striker.clear();}
        else if(_nonStrikerPlayerId==dismissedId){_nonStriker.clear();}
      });
      try{await _persistCurrentPlayers(eventId:event['id']?.toString());}catch(e){_show('Could not save pending replacement state: $e');}
      return;
    }
    final replacement=available.firstWhere((p)=>p['id'].toString()==chosenId);
    var matchedDismissedBatter = false;
    setState(() {
      if(_strikerPlayerId==dismissedId){
        _strikerPlayerId=chosenId;
        _striker.text=replacement['player_name'].toString();
        matchedDismissedBatter=true;
      }else if(_nonStrikerPlayerId==dismissedId){
        _nonStrikerPlayerId=chosenId;
        _nonStriker.text=replacement['player_name'].toString();
        matchedDismissedBatter=true;
      }
      if(matchedDismissedBatter){
        // The replacement is now confirmed: release the scoring lock,
        // while keeping the edit pencil until this batter faces a delivery.
        _replacementPending=false;
        _replacementBatterEditableId=chosenId;
      }
    });
    if(!matchedDismissedBatter){
      _show('Dismissed batter could not be matched to the active pair.');
      return;
    }
    try{await _persistCurrentPlayers(eventId:event['id']?.toString());}catch(e){_show('Could not save replacement batsman: $e');}
  }

  Future<void> _changeReplacementBatter(String activePlayerId) async {
    if(_busy || _replacementBatterEditableId!=activePlayerId || _strikerPlayerId==null || _nonStrikerPlayerId==null)return;
    final squad=_teamABatting?_teamASquad:_teamBSquad;
    final dismissedIds=_events.where((e)=>e['is_wicket']==true).map((e)=>e['dismissed_batter_player_id']?.toString()).whereType<String>().toSet();
    final otherActiveId=activePlayerId==_strikerPlayerId?_nonStrikerPlayerId:_strikerPlayerId;
    final eligible=squad.where((p){final id=p['id'].toString();return id!=activePlayerId&&id!=otherActiveId&&!dismissedIds.contains(id);}).toList();
    if(eligible.isEmpty){_show('No eligible replacement batsman is available.');return;}
    final recentIds=_teamABatting?_teamARecentIds:_teamBRecentIds;
    final chosen=await _pickSquadPlayer(eligible,title:'Change New Batsman',recentIds:recentIds);
    if(chosen==null||!mounted)return;
    final player=eligible.firstWhere((p)=>p['id'].toString()==chosen);
    setState(() { if(_strikerPlayerId==activePlayerId){_strikerPlayerId=chosen;_striker.text=player['player_name'].toString();}else{_nonStrikerPlayerId=chosen;_nonStriker.text=player['player_name'].toString();} _replacementBatterEditableId=chosen; });
    try{await _persistCurrentPlayers();}catch(e){_show('Could not save batsman change: $e');}
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final data = await _service.getBallEvents(widget.matchId, _innings, isSuperOver: _isSuperOver);
      final allEvents = await _service.getAllBallEvents(widget.matchId);
      if (mounted) setState(() { _events = data; _scorecardEvents = allEvents; });
      if (mounted && data.isNotEmpty) _scrollBallStripToLatest();
    } catch (e) {
      _show('Unable to load score: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String message,{bool good=false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message),backgroundColor:good?Colors.green:Colors.red));
  }

  Future<void> _swapStrike() async {
    if (_busy || _striker.text.trim().isEmpty || _nonStriker.text.trim().isEmpty) return;
    final oldName = _striker.text; final oldId = _strikerPlayerId;
    setState(() { _striker.text = _nonStriker.text; _strikerPlayerId = _nonStrikerPlayerId; _nonStriker.text = oldName; _nonStrikerPlayerId = oldId; });
    try { await _persistCurrentPlayers(); } catch (e) { _show('Could not save strike change: $e'); }
  }

  Future<void> _persistCurrentPlayers({bool saveAsOpening=false,bool clearOpening=false,String? eventId}) async {
    await _service.updateCurrentPlayers(widget.matchId,
      strikerPlayerId:_strikerPlayerId,strikerName:_striker.text.trim(),
      nonStrikerPlayerId:_nonStrikerPlayerId,nonStrikerName:_nonStriker.text.trim(),
      bowlerPlayerId:_bowlerPlayerId,bowlerName:_bowler.text.trim(),
      saveAsOpening:saveAsOpening||((eventId==null&&_lastRecordedEventId==null&&_events.isEmpty)&&!clearOpening),clearOpening:clearOpening,
      inningsNumber:_innings,isSuperOver:_isSuperOver,
    );
    final snapshotId=eventId??_lastRecordedEventId;
    if(snapshotId!=null&&snapshotId.isNotEmpty){
      await _service.updateBallEventAfterState(snapshotId,
        strikerPlayerId:_strikerPlayerId,strikerName:_striker.text.trim(),
        nonStrikerPlayerId:_nonStrikerPlayerId,nonStrikerName:_nonStriker.text.trim(),
        bowlerPlayerId:_bowlerPlayerId,bowlerName:_bowler.text.trim(),
      );
    }
  }

  Future<void> _record({int runs = 0, String extra = 'none', int extras = 0,
    bool wicket = false, int penalty = 0, String? wicketType, bool? superBallDelivery,
    bool boundary = false, String? note, String? dismissedBatterId, String? dismissedBatterName,
    String? fielderPlayerId,String? fielderName,String? fielder2PlayerId,String? fielder2Name,
    String? wicketkeeperPlayerId,String? wicketkeeperName,bool? countsAsLegalBall,bool allowAfterInningsLimit=false}) async {
    if (_busy) return;
    if (_replacementPending) {
      final latest=_events.isEmpty?null:_events.last;
      if(latest!=null && (latest['is_wicket']==true || latest['note']=='retired_hurt_batter')){
        await _selectReplacementForDismissal(latest);
      }else{
        _show('Select the new batsman after the wicket before scoring again.');
      }
      return;
    }
    if (!_lineupReady || _strikerPlayerId == null || _nonStrikerPlayerId == null || _bowlerPlayerId == null) {
      _show('Select opening players or replacement batsman before scoring.');
      return;
    }
    if(_currentInningsCompleted && !allowAfterInningsLimit){_show('This innings has ended. Use Undo or finish the match; no more deliveries can be recorded.');return;}
    if (_striker.text.trim().isEmpty || _nonStriker.text.trim().isEmpty ||
        _bowler.text.trim().isEmpty) {
      _show('Please enter batter and bowler names.');
      return;
    }
    if (_wickets >= _maxWickets && !allowAfterInningsLimit) {
      _show('All out: $_maxWickets wickets reached. Change innings to continue.');
      return;
    }
    if (_legalBalls >= _effectiveOversLimit * 6 && !allowAfterInningsLimit) {
      _show('Overs limit reached for this innings.');
      return;
    }
    setState(() => _busy = true);
    String? recordedEventId;
    try {
      final deliveryIsSuperBall = superBallDelivery ?? (_superBall && widget.superBallEnabled);
      final facedDeliveryPlayerId = _strikerPlayerId;
      final actualRuns = deliveryIsSuperBall ? runs * 2 : runs;
      final actualExtras = deliveryIsSuperBall ? extras * 2 : extras;
      final nextBall = _legalBalls;
      recordedEventId=await _service.addBallEvent(
        matchId: widget.matchId,
        inningsNumber: _innings,
        battingTeamId: _battingId,
        bowlingTeamId: _bowlingId,
        overNumber: nextBall ~/ 6,
        ballNumber: (nextBall % 6) + 1,
        strikerName: _striker.text,
        nonStrikerName: _nonStriker.text,
        bowlerName: _bowler.text,
        batterRuns: actualRuns,
        extraType: extra,
        extraRuns: actualExtras,
        isWicket: wicket,
        wicketType: wicketType,
        isSuperBall: deliveryIsSuperBall,
        isSuperOver: _isSuperOver,
        penaltyRuns: penalty,
        note: note ?? (boundary ? 'boundary_$runs' : null),
        strikerPlayerId: _strikerPlayerId,
        nonStrikerPlayerId: _nonStrikerPlayerId,
        bowlerPlayerId: _bowlerPlayerId,
        dismissedBatterPlayerId: dismissedBatterId,
        dismissedBatterName: dismissedBatterName,
        fielderPlayerId: fielderPlayerId,fielderName: fielderName,
        fielder2PlayerId: fielder2PlayerId,fielder2Name: fielder2Name,
        wicketkeeperPlayerId: wicketkeeperPlayerId,wicketkeeperName: wicketkeeperName,
        countsAsLegalBall: countsAsLegalBall,
      );
      _lastRecordedEventId=recordedEventId;
      if(mounted)setState(()=>_matchEventCount++);
      List<Map<String,dynamic>> data;
      try{
        data=await _service.getBallEvents(widget.matchId,_innings,isSuperOver:_isSuperOver);
      }catch(refreshError){
        final localEvent=<String,dynamic>{
          'id':recordedEventId,'match_id':widget.matchId,'innings_number':_innings,'batting_team_id':_battingId,'bowling_team_id':_bowlingId,
          'over_number':nextBall~/6,'ball_number':(nextBall%6)+1,'striker_name':_striker.text,'non_striker_name':_nonStriker.text,'bowler_name':_bowler.text,
          'batter_runs':actualRuns,'extra_type':extra,'extra_runs':actualExtras,'is_wicket':wicket,'wicket_type':wicketType,
          'is_super_ball':deliveryIsSuperBall,'is_super_over':_isSuperOver,'penalty_runs':penalty,'note':note??(boundary?'boundary_$runs':null),
          'striker_player_id':_strikerPlayerId,'non_striker_player_id':_nonStrikerPlayerId,'bowler_player_id':_bowlerPlayerId,
          'dismissed_batter_player_id':dismissedBatterId,'dismissed_batter_name':dismissedBatterName,
          'fielder_player_id':fielderPlayerId,'fielder_name':fielderName,'fielder2_player_id':fielder2PlayerId,'fielder2_name':fielder2Name,
          'wicketkeeper_player_id':wicketkeeperPlayerId,'wicketkeeper_name':wicketkeeperName,
          'counts_as_legal_ball':countsAsLegalBall??!['wide','no_ball'].contains(extra),'created_at':DateTime.now().toUtc().toIso8601String(),
        };
        data=[..._events,localEvent];
        _show('Ball recorded; score refresh is temporarily unavailable.');
      }
      if (mounted && wicket && _wickets < _maxWickets) setState(() => _replacementPending = true);
      final isLegalDelivery = countsAsLegalBall ?? !['wide', 'no_ball'].contains(extra);
      // Score multipliers affect the team total, not physical strike rotation. Wide/No-ball base extras are not completed runs.
      final isManualAdjustment = note=='manual_add_runs' || note=='manual_penalty' || (note?.startsWith('manual_ball_') ?? false) || (note?.startsWith('manual_no_ball_') ?? false) || (note?.startsWith('retired_hurt_') ?? false);
      final isNoBallBye = (note?.startsWith('nb_bye:') ?? false) || (note?.startsWith('nb_leg_bye:') ?? false);
      final physicalExtras = (extra=='wide' || extra=='no_ball' || isNoBallBye) ? (extras>0?extras-1:0) : extras;
      final physicalRuns = isManualAdjustment ? 0 : runs + physicalExtras;
      final legalBallCount = data.where((event) => event['counts_as_legal_ball'] == true).length;
      final rotateForRuns = physicalRuns.isOdd;
      final rotateAtOverEnd = isLegalDelivery && !isManualAdjustment && legalBallCount > 0 && legalBallCount % 6 == 0;
      if (rotateForRuns != rotateAtOverEnd) {
        final oldStriker = _striker.text;
        _striker.text = _nonStriker.text;
        _nonStriker.text = oldStriker;
        final oldStrikerId = _strikerPlayerId;
        _strikerPlayerId = _nonStrikerPlayerId;
        _nonStrikerPlayerId = oldStrikerId;
      }
      final reachedOversLimit = legalBallCount >= _effectiveOversLimit * 6;
      final reachedWicketsLimit = data.where((event) => event['is_wicket'] == true).length >= _maxWickets;
      final chasedTarget = _innings == 2 && !_isSuperOver && _targetRuns != null &&
        data.fold<int>(0, (sum, event) => sum + (event['batter_runs'] as int? ?? 0) +
          (event['extra_runs'] as int? ?? 0) - (event['penalty_runs'] as int? ?? 0)) >= _targetRuns!;
      final inningsHasEnded = reachedOversLimit || reachedWicketsLimit || chasedTarget;
      if (mounted) setState(() { _events = data; if (inningsHasEnded) _currentInningsCompleted = true; if(facedDeliveryPlayerId==_replacementBatterEditableId) _replacementBatterEditableId=null; });
      if (mounted && data.isNotEmpty) _scrollBallStripToLatest();
      if (inningsHasEnded) {
        try { await _service.updateCurrentInnings(widget.matchId, _innings, _isSuperOver, inningsCompleted: true,
          superOverFirstBattingTeamId: _superOverFirstBattingTeamId); }
        catch (e) { _show('Innings reached its end condition, but completion status could not be saved: $e'); }
      }
      try{await _persistCurrentPlayers(eventId:recordedEventId);}catch(e){_show('Ball recorded, but current player state could not be saved: $e');}
      // Prompt for a new bowler immediately after each completed over, unless innings ended.
      if(rotateAtOverEnd && !inningsHasEnded && mounted){
        setState(()=>_lastOverBowlerPlayerId=_bowlerPlayerId);
        await _selectBowler(requireDifferentFromPrevious:true,excludeLastOverBowler:true);
      }
    } catch (e) {
      _show('Could not record ball: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undoLastBall() async {
    if(_busy||_matchEventCount==0)return;
    setState(()=>_busy=true);
    try{
    final allEvents=await _service.getAllBallEvents(widget.matchId);
    if(allEvents.isEmpty)return;
    final latest=allEvents.last,eventId=latest['id']?.toString();
    if(eventId==null||eventId.isEmpty)return;
    if(!mounted)return;
      await _service.deleteBallEvent(eventId);
      final remaining=await _service.getAllBallEvents(widget.matchId);
      if(mounted)setState(()=>_matchEventCount=remaining.length);
      _currentInningsCompleted=false;

      if(remaining.isEmpty){
        final matchInfo=await _service.getMatch(widget.matchId);
        final firstId=matchInfo['batting_first_team_id']?.toString()??widget.teamAId;
        final savedLineup=await _service.getInningsLineup(widget.matchId,1,isSuperOver:false);
        await _service.updateCurrentInnings(widget.matchId,1,false,inningsCompleted:false,clearSuperOverFirstBattingTeamId:true,clearPlayers:true);
        if(!mounted)return;
        final savedStrikerId=savedLineup?['striker_player_id']?.toString(),savedNonStrikerId=savedLineup?['non_striker_player_id']?.toString(),savedBowlerId=savedLineup?['bowler_player_id']?.toString();
        final savedStrikerName=(savedLineup?['striker_name']??'').toString(),savedNonStrikerName=(savedLineup?['non_striker_name']??'').toString(),savedBowlerName=(savedLineup?['bowler_name']??'').toString();
        final hasSavedLineup=savedStrikerId!=null&&savedNonStrikerId!=null&&savedBowlerId!=null&&savedStrikerName.isNotEmpty&&savedNonStrikerName.isNotEmpty&&savedBowlerName.isNotEmpty;
        setState(() {
          _innings=1;_isSuperOver=false;_teamABatting=firstId==widget.teamAId;_superOverFirstBattingTeamId=null;
          _currentInningsCompleted=false;_events=[];_lastRecordedEventId=null;_replacementPending=false;
          if(hasSavedLineup){
            _striker.text=savedStrikerName;_strikerPlayerId=savedStrikerId;
            _nonStriker.text=savedNonStrikerName;_nonStrikerPlayerId=savedNonStrikerId;
            _bowler.text=savedBowlerName;_bowlerPlayerId=savedBowlerId;_lineupReady=true;
          }else{
            _lineupReady=false;_striker.clear();_nonStriker.clear();_bowler.clear();_strikerPlayerId=null;_nonStrikerPlayerId=null;_bowlerPlayerId=null;
          }
        });
        if(hasSavedLineup){await _persistCurrentPlayers(saveAsOpening:true);}else{await _chooseOpeningLineup();}
      }else{
        final last=remaining.last;
        final newInnings=last['innings_number'] as int? ?? 1;
        final newIsSuperOver=last['is_super_over']==true;
        final currentEvents=await _service.getBallEvents(widget.matchId,newInnings,isSuperOver:newIsSuperOver);
        final matchInfo=await _service.getMatch(widget.matchId);
        String? firstSuperId;
        if(newIsSuperOver){
          firstSuperId=matchInfo['super_over_first_batting_team_id']?.toString();
          if(firstSuperId==null||firstSuperId.isEmpty){
            final firstRound=await _service.getBallEvents(widget.matchId,5,isSuperOver:true);
            firstSuperId=firstRound.isEmpty?widget.teamBId:firstRound.first['batting_team_id']?.toString()??widget.teamBId;
          }
        }
        final crossedInnings=newInnings!=_innings||newIsSuperOver!=_isSuperOver;
        await _service.updateCurrentInnings(widget.matchId,newInnings,newIsSuperOver,inningsCompleted:false,superOverFirstBattingTeamId:firstSuperId,clearSuperOverFirstBattingTeamId:!newIsSuperOver,clearPlayers:crossedInnings);
        if(!mounted)return;
        setState(() {
          _innings=newInnings;_isSuperOver=newIsSuperOver;_teamABatting=last['batting_team_id']?.toString()==widget.teamAId;
          _superOverFirstBattingTeamId=firstSuperId;_currentInningsCompleted=false;_events=currentEvents;
          _lastRecordedEventId=currentEvents.isEmpty?null:currentEvents.last['id']?.toString();_replacementPending=false;
        });
        if(currentEvents.isNotEmpty){
          final stateEvent=currentEvents.last;
          final strikerId=stateEvent['striker_player_id_after']?.toString(),nonStrikerId=stateEvent['non_striker_player_id_after']?.toString(),bowlerId=stateEvent['bowler_player_id_after']?.toString();
          final strikerName=(stateEvent['striker_name_after']??'').toString(),nonStrikerName=(stateEvent['non_striker_name_after']??'').toString(),bowlerName=(stateEvent['bowler_name_after']??'').toString();
          final hasSnapshot=strikerId!=null&&nonStrikerId!=null&&bowlerId!=null&&strikerName.isNotEmpty&&nonStrikerName.isNotEmpty&&bowlerName.isNotEmpty;
          setState(() {
            if(hasSnapshot){
              _striker.text=strikerName;_strikerPlayerId=strikerId;
              _nonStriker.text=nonStrikerName;_nonStrikerPlayerId=nonStrikerId;
              _bowler.text=bowlerName;_bowlerPlayerId=bowlerId;_lineupReady=true;
            }else{
              _restoreLegacyActivePlayers(currentEvents);
            }
          });
          await _persistCurrentPlayers(eventId:_lastRecordedEventId);
          final dismissedId=stateEvent['dismissed_batter_player_id']?.toString();
          if((stateEvent['is_wicket']==true||stateEvent['note']=='retired_hurt_batter')&&dismissedId!=null&&(_strikerPlayerId==dismissedId||_nonStrikerPlayerId==dismissedId)&&_wickets<_maxWickets){
            setState(()=>_replacementPending=true);
            await _selectReplacementForDismissal(stateEvent);
          }else if(stateEvent['note']=='retired_hurt_bowler'&&stateEvent['bowler_player_id']?.toString()==_bowlerPlayerId){
            await _selectReplacementBowlerForRetiredHurt(stateEvent);
          }
        }else{
          setState(() {_lineupReady=false;_striker.clear();_nonStriker.clear();_bowler.clear();_strikerPlayerId=null;_nonStrikerPlayerId=null;_bowlerPlayerId=null;});
          await _chooseOpeningLineup();
        }
        if(mounted&&_innings==2&&!_isSuperOver)await _refreshTarget();
      }
      // Keep undo silent for fast scoring; no confirmation or success snackbar.
    }catch(e){_show('Undo failed: $e');}
    finally{if(mounted)setState(()=>_busy=false);}
  }


  Future<int?> _selectPenaltyRuns({required String title, required String prompt}) async {
    return showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF395487),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(prompt, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        actions: [
          Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
            for (int n = 1; n <= 6; n++)
              SizedBox(width: 48, height: 48, child: ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, n),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF2E9D8), foregroundColor: Colors.black, shape: const CircleBorder(), padding: EdgeInsets.zero),
                child: Text('-$n', style: const TextStyle(fontWeight: FontWeight.bold)),
              )),
          ]),
        ],
      ),
    );
  }

  Future<String?> _selectWicketType() async {
    const dismissals = [
      ('Bowled', 'bowled'), ('Caught', 'caught'), ('Stumped', 'stumped'),
      ('LBW', 'lbw'), ('Run Out', 'run_out'), ('Mankad', 'mankad'),
      ('Retired', 'retired'), ('Over The Fence', 'over_the_fence'),
      ('One Hand One Bounce', 'one_hand_one_bounce'),
      ('Obstructing The Field', 'obstructing_field'),
      ('Hit Wicket', 'hit_wicket'), ('Hit The Ball Twice', 'hit_ball_twice'),
      ('Timed Out', 'timed_out'),
    ];
    return showDialog<String>(context: context, builder: (ctx)=>AlertDialog(
      backgroundColor: const Color(0xFF395487),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text('Select dismissal', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      content: SizedBox(width: 420, height: 380, child: ListView(
        children: [for (final item in dismissals)
          Card(color: const Color(0xFFF2E9D8), margin: const EdgeInsets.symmetric(vertical: 3), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), child: ListTile(
            title: Text(item.$1, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w600)), trailing: const Icon(Icons.chevron_right, color: Colors.black),
            onTap: ()=>Navigator.pop(ctx,item.$2)))],
      )),
    ));
  }

  Future<Map<String, dynamic>?> _selectOutBatter() async {
    final id = await showDialog<String>(context: context, builder: (ctx)=>AlertDialog(
      title: const Text('Select dismissed batsman'),
      content: const Text('Choose which current batter is out.'),
      actions: [
        TextButton(onPressed:()=>Navigator.pop(ctx,_strikerPlayerId),child:Text('Striker: '+_striker.text)),
        TextButton(onPressed:()=>Navigator.pop(ctx,_nonStrikerPlayerId),child:Text('Non-striker: '+_nonStriker.text)),
      ],
    ));
    if (id==null || !mounted) return null;
    final squad=_teamABatting ? _teamASquad : _teamBSquad;
    final player=squad.firstWhere((p)=>p['id'].toString()==id);
    return {'id':id,'name':player['player_name'].toString()};
  }

  Future<Map<String,dynamic>?> _selectFielder({String title='Select Fielder'}) async {
    final squad=_teamABatting?_teamBSquad:_teamASquad;
    if(squad.isEmpty){_show('The fielding team squad is empty.');return null;}
    final recentIds=_teamABatting?_teamBRecentIds:_teamARecentIds;
    final id=await _pickSquadPlayer(squad,title:title,recentIds:recentIds);
    if(id==null||!mounted)return null;
    final player=squad.firstWhere((p)=>p['id'].toString()==id);
    return {'id':id,'name':player['player_name'].toString()};
  }


  Future<Map<String,dynamic>?> _selectStumpingDetails() async {
    final squad=_teamABatting?_teamBSquad:_teamASquad;
    if(squad.isEmpty){_show('The fielding team squad is empty.');return null;}
    final recentIds=_teamABatting?_teamBRecentIds:_teamARecentIds;
    final search=TextEditingController();
    String? keeperId;
    bool wide=false;
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setDialogState){
      final query=search.text.trim().toLowerCase();
      final filtered=squad.where((p)=>(p['player_name']??'').toString().toLowerCase().contains(query)).toList()
        ..sort((a,b){final ai=recentIds.indexOf(a['id'].toString()),bi=recentIds.indexOf(b['id'].toString());if(ai>=0&&bi>=0)return ai.compareTo(bi);if(ai>=0)return -1;if(bi>=0)return 1;return (a['player_name']??'').toString().compareTo((b['player_name']??'').toString());});
      return AlertDialog(
        title:const Text('Stumped'),
        content:SizedBox(width:440,height:440,child:Column(children:[
          SwitchListTile(title:const Text('Wide delivery'),subtitle:const Text('Wide adds 1 extra and does not count as a ball'),value:wide,onChanged:(v)=>setDialogState(()=>wide=v)),
          TextField(controller:search,decoration:const InputDecoration(labelText:'Search wicketkeepers',prefixIcon:Icon(Icons.search),border:OutlineInputBorder()),onChanged:(_)=>setDialogState((){})),
          const SizedBox(height:8),
          Expanded(child:filtered.isEmpty?const Center(child:Text('No matching players.')):ListView.builder(itemCount:filtered.length,itemBuilder:(ctx,index){
            final player=filtered[index],id=player['id'].toString(),isRecent=recentIds.contains(id);
            return ListTile(leading:Icon(isRecent?Icons.history:Icons.person),title:Text(player['player_name'].toString()),trailing:Radio<String>(value:id,groupValue:keeperId,onChanged:(v)=>setDialogState(()=>keeperId=v)),onTap:()=>setDialogState(()=>keeperId=id));
          })),
        ])),
        actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,null),child:const Text('Cancel')),FilledButton(onPressed:keeperId==null?null:()=>Navigator.pop(dialogContext,{'keeperId':keeperId,'wide':wide}),child:const Text('Done'))],
      );
    }));
    search.dispose();
    if(result==null||!mounted)return null;
    final keeper=squad.firstWhere((p)=>p['id'].toString()==result['keeperId']);
    return {'id':result['keeperId'],'name':keeper['player_name'].toString(),'wide':result['wide']};
  }


  Future<String?> _selectHitWicketDelivery() async {
    return showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Hit Wicket'),
      content:const Text('Select delivery type.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,'legal'),child:const Text('Legal Ball')),
        TextButton(onPressed:()=>Navigator.pop(ctx,'wide'),child:const Text('Wide Ball')),
      ],
    ));
  }

  Future<Map<String, dynamic>?> _runOutForm({bool obstruction = false}) async {
    final batting = _teamABatting ? _teamASquad : _teamBSquad;
    final fielding = _teamABatting ? _teamBSquad : _teamASquad;
    final activeBatters = batting.where((p) =>
      p['id'].toString() == _strikerPlayerId || p['id'].toString() == _nonStrikerPlayerId).toList();
    if (activeBatters.length < 2 || (!obstruction && fielding.isEmpty)) {
      _show('This dismissal form needs both current batsmen and the required squad players.');
      return null;
    }

    String? outId;
    String? fielder1Id;
    String? fielder2Id;
    final recentFielders = _teamABatting ? _teamBRecentIds : _teamARecentIds;
    bool includeFielder2 = false;
    int completedRuns = 0;
    String runType = 'none';
    String deliveryType = 'none';

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) {
        final selectedOut = activeBatters.where((p) => p['id'].toString() == outId).firstOrNull;
        final selectedFielder1 = fielding.where((p) => p['id'].toString() == fielder1Id).firstOrNull;
        final selectedFielder2 = fielding.where((p) => p['id'].toString() == fielder2Id).firstOrNull;
        Widget sectionTitle(String title, {String? subtitle}) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Align(alignment: Alignment.centerLeft, child: Text(title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF202124)))),
            if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(subtitle,
              style: const TextStyle(fontSize: 11, color: Colors.black54))),
          ]),
        );
        Widget playerCard(Map<String, dynamic> player, bool selected, VoidCallback onTap) =>
          Expanded(child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(12),
            child: Container(padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              decoration: BoxDecoration(color: selected ? const Color(0xFFE8F0FE) : Colors.white,
                border: Border.all(color: selected ? const Color(0xFF075A9E) : const Color(0xFFD9DEE7), width: selected ? 2 : 1),
                borderRadius: BorderRadius.circular(12)),
              child: Column(children: [
                CircleAvatar(radius: 22, backgroundColor: const Color(0xFFE8F0FE),
                  child: Text((player['player_name'] ?? '?').toString().trim().isEmpty ? '?' :
                    (player['player_name'] ?? '?').toString().trim().substring(0, 1).toUpperCase(),
                    style: const TextStyle(color: Color(0xFF075A9E), fontWeight: FontWeight.bold))),
                const SizedBox(height: 7),
                Text(player['player_name'].toString(), textAlign: TextAlign.center, maxLines: 2,
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                if (selected) const Padding(padding: EdgeInsets.only(top: 4), child: Icon(Icons.check_circle, color: Color(0xFF075A9E), size: 17)),
              ]),
            )));
        Widget selectFielderButton(String label, Map<String, dynamic>? player, VoidCallback onTap) =>
          SizedBox(width: double.infinity, child: OutlinedButton(
            onPressed: onTap, style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
              side: const BorderSide(color: Color(0xFFD9DEE7)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: Row(children: [
              CircleAvatar(radius: 17, backgroundColor: const Color(0xFFE8F0FE),
                child: Icon(player == null ? Icons.add : Icons.person, color: const Color(0xFF075A9E), size: 19)),
              const SizedBox(width: 10),
              Expanded(child: Text(player == null ? label : player['player_name'].toString(),
                style: const TextStyle(color: Color(0xFF202124), fontWeight: FontWeight.w600))),
              if (player != null) const Icon(Icons.edit, size: 17, color: Color(0xFF075A9E)),
            ]),
          ));
        Widget choice(String label, bool selected, VoidCallback onTap, {double width = 54}) =>
          SizedBox(width: width, height: 43, child: OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              backgroundColor: selected ? const Color(0xFFE8F0FE) : Colors.white,
              foregroundColor: selected ? const Color(0xFF075A9E) : const Color(0xFF202124),
              side: BorderSide(color: selected ? const Color(0xFF075A9E) : const Color(0xFFD9DEE7), width: selected ? 2 : 1),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold))));
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 470, maxHeight: 720),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: const BoxDecoration(color: Color(0xFF075A9E),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                  border: Border(bottom: BorderSide(color: Color(0xFFF59E0B), width: 2))),
                child: Row(children: [
                  IconButton(onPressed: () => Navigator.pop(ctx, null),
                    icon: const Icon(Icons.close, color: Colors.white)),
                  Expanded(child: Text(obstruction ? 'Obstructing The Field' : 'Run Out', textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold))),
                  const SizedBox(width: 48),
                ])),
              Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  sectionTitle('Select the batsman *'),
                  Row(children: [
                    playerCard(activeBatters[0], outId == activeBatters[0]['id'].toString(),
                      () => setDialogState(() => outId = activeBatters[0]['id'].toString())),
                    const SizedBox(width: 10),
                    playerCard(activeBatters[1], outId == activeBatters[1]['id'].toString(),
                      () => setDialogState(() => outId = activeBatters[1]['id'].toString())),
                  ]),
                  sectionTitle('Select fielder', subtitle: obstruction ? 'Fielder is optional' : 'Fielder 01 is mandatory'),
                  selectFielderButton(obstruction ? 'Fielder (optional)' : 'Fielder 01 *', selectedFielder1, () async {
                    final id = await _pickSquadPlayer(fielding, title: obstruction ? 'Select Fielder' : 'Select Fielder 01',
                      excludedIds: {if (fielder2Id != null) fielder2Id!}, recentIds: recentFielders);
                    if (id != null) setDialogState(() => fielder1Id = id);
                  }),
                  if (!obstruction) ...[
                    const SizedBox(height: 7),
                    Row(children: [
                      Checkbox(value: includeFielder2, activeColor: const Color(0xFF075A9E),
                        onChanged: (v) => setDialogState(() { includeFielder2 = v ?? false; if (!includeFielder2) fielder2Id = null; })),
                      const Expanded(child: Text('Add Fielder 02 (optional)', style: TextStyle(fontSize: 13))),
                    ]),
                    if (includeFielder2) selectFielderButton('Select Fielder 02', selectedFielder2, () async {
                      final id = await _pickSquadPlayer(fielding, title: 'Select Fielder 02',
                        excludedIds: {if (fielder1Id != null) fielder1Id!}, recentIds: recentFielders);
                      if (id != null) setDialogState(() => fielder2Id = id);
                    }),
                  ],
                  sectionTitle('Did batsman complete any runs? (optional)'),
                  Wrap(spacing: 7, runSpacing: 7, children: [
                    for (int n = 1; n <= 7; n++)
                      choice('$n', completedRuns == n, () => setDialogState(() => completedRuns = n)),
                    choice('None', completedRuns == 0, () => setDialogState(() => completedRuns = 0), width: 62),
                  ]),
                  sectionTitle('Is that a byes or leg bye? (optional)'),
                  Row(children: [
                    Expanded(child: choice('Byes', runType == 'bye', () => setDialogState(() => runType = runType == 'bye' ? 'none' : 'bye'), width: double.infinity)),
                    const SizedBox(width: 9),
                    Expanded(child: choice('Leg Byes', runType == 'leg_bye', () => setDialogState(() => runType = runType == 'leg_bye' ? 'none' : 'leg_bye'), width: double.infinity)),
                  ]),
                  sectionTitle('Is that a no ball or wide? (optional)'),
                  Row(children: [
                    Expanded(child: choice('No Ball', deliveryType == 'no_ball', () => setDialogState(() => deliveryType = deliveryType == 'no_ball' ? 'none' : 'no_ball'), width: double.infinity)),
                    const SizedBox(width: 9),
                    Expanded(child: choice('Wide', deliveryType == 'wide', () => setDialogState(() {
                      deliveryType = deliveryType == 'wide' ? 'none' : 'wide';
                      if (deliveryType == 'wide') runType = 'none';
                    }), width: double.infinity)),
                  ]),
                ]))),
              Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 14), child: SizedBox(width: double.infinity, height: 48,
                child: ElevatedButton(
                  onPressed: outId != null && (obstruction || fielder1Id != null) && (obstruction || !includeFielder2 || fielder2Id != null) ? () =>
                    Navigator.pop(ctx, {'outId': outId, 'fielder1Id': fielder1Id, 'fielder2Id': includeFielder2 ? fielder2Id : null,
                      'completedRuns': completedRuns, 'runType': runType, 'deliveryType': deliveryType}) : null,
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF075A9E), foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: const Text('DONE', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))))),
            ]),
          ),
        );
      }),
    );
    if (result == null || !mounted) return null;

    final out = activeBatters.firstWhere((p) => p['id'].toString() == result['outId']);
    final fielder1IdResult = result['fielder1Id']?.toString();
    final fielder1 = fielder1IdResult == null ? null : fielding.firstWhere((p) => p['id'].toString() == fielder1IdResult);
    final fielder2IdResult = result['fielder2Id']?.toString();
    final fielder2 = fielder2IdResult == null ? null : fielding.firstWhere((p) => p['id'].toString() == fielder2IdResult);
    final runs = result['completedRuns'] as int? ?? 0;
    final runTypeResult = result['runType'].toString();
    final deliveryTypeResult = result['deliveryType'].toString();

    var actualRuns = runs;
    var extra = 'none';
    var extras = 0;
    var countsLegal = true;
    var note = '${obstruction ? 'obstruction_field' : 'run_out'}_form|run_type=$runTypeResult|delivery_type=$deliveryTypeResult';

    if (deliveryTypeResult == 'wide') {
      extra = 'wide';
      extras = runs + 1;
      actualRuns = 0;
      countsLegal = false;
      note = 'wide_additional:$runs';
    } else if (deliveryTypeResult == 'no_ball') {
      countsLegal = false;
      if (runTypeResult == 'bye' || runTypeResult == 'leg_bye') {
        extra = runTypeResult;
        extras = runs + 1;
        actualRuns = 0;
        note = runTypeResult == 'bye' ? 'nb_bye:$runs' : 'nb_leg_bye:$runs';
      } else {
        extra = 'no_ball';
        extras = 1;
        note = 'run_out_nb_bat:$runs';
      }
    } else if (runTypeResult == 'bye' || runTypeResult == 'leg_bye') {
      extra = runTypeResult;
      extras = runs;
      actualRuns = 0;
    }

    return {
      'dismissedBatterId': result['outId'], 'dismissedBatterName': out['player_name'].toString(),
      'runs': actualRuns, 'extra': extra, 'extras': extras, 'countsAsLegalBall': countsLegal,
      'fielderPlayerId': fielder1IdResult, 'fielderName': fielder1?['player_name']?.toString(),
      'fielder2PlayerId': fielder2IdResult, 'fielder2Name': fielder2?['player_name']?.toString(),
      'note': note,
    };
  }

  Future<Map<String, dynamic>?> _collectDismissalDetails(String dismissal) async {
    if(dismissal=='run_out') return _runOutForm();
    if(dismissal=='obstructing_field') return _runOutForm(obstruction:true);
    final out=await _selectOutBatter();
    if(out==null)return null;
    final details=<String,dynamic>{
      'dismissedBatterId':out['id'],'dismissedBatterName':out['name'],
      'runs':0,'extra':'none','extras':0,'countsAsLegalBall':dismissal!='mankad',
      'fielderPlayerId':null,'fielderName':null,'fielder2PlayerId':null,'fielder2Name':null,
      'wicketkeeperPlayerId':null,'wicketkeeperName':null,'note':null,
    };
    if(dismissal=='caught' || dismissal=='one_hand_one_bounce'){
      final fielder=await _selectFielder(title:dismissal=='caught'?'Select Catching Fielder':'Select Fielder');
      if(fielder==null)return null;
      details['fielderPlayerId']=fielder['id'];details['fielderName']=fielder['name'];
    }else if(dismissal=='stumped'){
      final keeper=await _selectStumpingDetails();
      if(keeper==null)return null;
      details['wicketkeeperPlayerId']=keeper['id'];details['wicketkeeperName']=keeper['name'];
      if(keeper['wide']==true){details['extra']='wide';details['extras']=1;details['countsAsLegalBall']=false;}
    }else if(dismissal=='hit_wicket'){
      final delivery=await _selectHitWicketDelivery();
      if(delivery==null)return null;
      if(delivery=='wide'){details['extra']='wide';details['extras']=1;details['countsAsLegalBall']=false;}
    }else if(dismissal=='retired'){
      details['countsAsLegalBall']=false;
    }
    return details;
  }

  Future<void> _wicket() async {
    final dismissal=await _selectWicketType();
    if(dismissal==null || !mounted)return;
    final details=await _collectDismissalDetails(dismissal);
    if(details==null || !mounted)return;
    final isSuperBallDelivery=_superBall && widget.superBallEnabled;
    var penalty=0;
    if(isSuperBallDelivery){
      final selectedPenalty=await _selectPenaltyRuns(title:'Super Ball: Wicket',prompt:'How many runs should be deducted from the team score?');
      if(selectedPenalty==null || !mounted)return;
      penalty=selectedPenalty;
    }
    await _record(
      runs:details['runs'] as int? ?? 0,
      extra:details['extra']?.toString() ?? 'none',
      extras:details['extras'] as int? ?? 0,
      wicket:true,penalty:penalty,wicketType:dismissal,
      superBallDelivery:isSuperBallDelivery,
      dismissedBatterId:details['dismissedBatterId']?.toString(),
      dismissedBatterName:details['dismissedBatterName']?.toString(),
      fielderPlayerId:details['fielderPlayerId']?.toString(),fielderName:details['fielderName']?.toString(),
      fielder2PlayerId:details['fielder2PlayerId']?.toString(),fielder2Name:details['fielder2Name']?.toString(),
      wicketkeeperPlayerId:details['wicketkeeperPlayerId']?.toString(),wicketkeeperName:details['wicketkeeperName']?.toString(),
      note:details['note']?.toString(),countsAsLegalBall:details['countsAsLegalBall'] as bool?,
    );
    if(_events.isNotEmpty && _events.last['is_wicket']==true && _wickets<_maxWickets) await _selectReplacementForDismissal(_events.last);
  }

  Future<void> _outWithPenalty() async {
    if(!widget.outPenaltyEnabled || _busy)return;
    final dismissal=await _selectWicketType();
    if(dismissal==null || !mounted)return;
    final details=await _collectDismissalDetails(dismissal);
    if(details==null || !mounted)return;
    final deduction=await _selectPenaltyRuns(title:'Out with Penalty',prompt:'Select 1–6 runs to deduct from the team total.');
    if(deduction==null || !mounted)return;
    await _record(
      runs:details['runs'] as int? ?? 0,extra:details['extra']?.toString() ?? 'none',extras:details['extras'] as int? ?? 0,
      wicket:true,penalty:deduction,wicketType:dismissal,superBallDelivery:false,
      dismissedBatterId:details['dismissedBatterId']?.toString(),dismissedBatterName:details['dismissedBatterName']?.toString(),
      fielderPlayerId:details['fielderPlayerId']?.toString(),fielderName:details['fielderName']?.toString(),
      fielder2PlayerId:details['fielder2PlayerId']?.toString(),fielder2Name:details['fielder2Name']?.toString(),
      wicketkeeperPlayerId:details['wicketkeeperPlayerId']?.toString(),wicketkeeperName:details['wicketkeeperName']?.toString(),
      note:details['note']?.toString(),countsAsLegalBall:details['countsAsLegalBall'] as bool?,
    );
    if(_events.isNotEmpty && _events.last['is_wicket']==true && _wickets<_maxWickets) await _selectReplacementForDismissal(_events.last);
  }

  Future<void> _manualRuns(int amount) async {
    await _record(runs: amount, note: 'manual_run_entry');
  }

  Future<void> _selectByeRuns(String type) async {
    if (type == 'leg_bye' || type == 'bye') {
      setState(() {
        _showLegByeMenu = type == 'leg_bye';
        _showByeMenu = type == 'bye';
      });
      return;
    }
    final amount = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF395487),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(type == 'bye' ? 'Byes' : 'Leg Byes', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: SizedBox(width: 320, child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Select completed runs', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 18),
          Wrap(alignment: WrapAlignment.center, spacing: 14, runSpacing: 14, children: [
            for (int n = 1; n <= 7; n++)
              SizedBox(width: 58, height: 58, child: ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, n),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF2E9D8), foregroundColor: Colors.black, shape: const CircleBorder(), padding: EdgeInsets.zero),
                child: Text('$n', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              )),],
          ),
        ])),
      ),
    );
    if (amount == null || !mounted) return;
    await _record(extra: type, extras: amount);
  }

  Future<int?> _selectNumericAmount({required String title,required String prompt}) async {
    final controller=TextEditingController();
    final amount=await showDialog<int>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(prompt),
        const SizedBox(height:12),
        TextField(controller:controller,keyboardType:TextInputType.number,autofocus:true,decoration:const InputDecoration(labelText:'Runs (numeric only)',border:OutlineInputBorder())),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,null),child:const Text('Cancel')),FilledButton(onPressed:(){
        final value=int.tryParse(controller.text.trim());
        if(value==null||value<1){ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Enter a positive numeric value.')));}
        else Navigator.pop(ctx,value);
      },child:const Text('Confirm'))],
    ));
    controller.dispose();
    return amount;
  }

  Future<void> _selectReplacementBowlerForRetiredHurt(Map<String,dynamic> event) async {
    final dismissedBowlerId=event['bowler_player_id']?.toString()??_bowlerPlayerId;
    final bowlingSquad=_teamABatting?_teamBSquad:_teamASquad;
    final available=bowlingSquad.where((p)=>p['id'].toString()!=dismissedBowlerId).toList();
    if(available.isEmpty){_show('No replacement bowler is available in the bowling squad.');return;}
    final recentIds=_teamABatting?_teamBRecentIds:_teamARecentIds;
    final id=await _pickSquadPlayer(available,title:'Select Replacement Bowler',recentIds:recentIds);
    if(id==null||!mounted)return;
    final replacement=available.firstWhere((p)=>p['id'].toString()==id);
    setState(() {_bowlerPlayerId=id;_bowler.text=replacement['player_name'].toString();});
    await _persistCurrentPlayers(eventId:event['id']?.toString());
  }

  Future<void> _retiredHurt() async {
    if (_busy || !_lineupReady) return;
    final out = await _selectOutBatter();
    if (out == null || !mounted) return;
    await _record(
      wicket: false,
      superBallDelivery: false,
      countsAsLegalBall: false,
      note: 'retired_hurt_batter',
      dismissedBatterId: out['id'].toString(),
      dismissedBatterName: out['name'].toString(),
      allowAfterInningsLimit: true,
    );
    if (_events.isNotEmpty && _events.last['note'] == 'retired_hurt_batter') {
      setState(() => _replacementPending = true);
      await _selectReplacementForDismissal(_events.last);
    }
  }

  Future<void> _abandonMatch() async {
    if(_busy)return;
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Abandon Match?'),
      content:const Text('The match will end as Abandoned / No Result. Both teams will receive 1 point.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Continue Match')),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Abandon',style:TextStyle(color:Colors.red)))],
    ));
    if(confirmed!=true || !mounted)return;
    try{
      await _service.updateMatchStatus(widget.matchId,'abandoned');
      _show('Match abandoned. Points are divided 1/1.',good:true);
      if(mounted)Navigator.pop(context);
    }catch(e){_show('Could not abandon match: $e');}
  }

  Future<void> _manualAddRuns() async {
    if(_busy)return;
    final amount=await _selectNumericAmount(title:'Add Runs',prompt:'Add runs to the team total only. These runs are not credited to a batter.');
    if(amount==null||!mounted)return;
    await _record(extras:amount,extra:'none',superBallDelivery:false,countsAsLegalBall:false,note:'manual_add_runs',allowAfterInningsLimit:true);
  }

  Future<void> _manualPenalty() async {
    if(_busy)return;
    final amount=await _selectNumericAmount(title:'Penalty',prompt:'Deduct the entered runs from the team score.');
    if(amount==null||!mounted)return;
    await _record(penalty:amount,superBallDelivery:false,countsAsLegalBall:false,note:'manual_penalty',allowAfterInningsLimit:true);
  }

  Future<void> _openMatchSettings() async {
    final matchInfo=await _service.getMatch(widget.matchId);
    var canCorrectToss=true;
    for(var n=1;n<=widget.inningsPerTeam*2;n++){
      final events=await _service.getBallEvents(widget.matchId,n,isSuperOver:false);
      if(events.isNotEmpty){canCorrectToss=false;break;}
    }
    final oversController=TextEditingController(text:_oversLimit.toString());
    final wicketsController=TextEditingController(text:_wicketsLimit.toString());
    String format=_matchFormat;
    String tossWinner=(matchInfo['toss_winner_team_id']??widget.teamAId).toString();
    String tossDecision=(matchInfo['toss_decision']??'bat').toString();
    String battingFirst=(matchInfo['batting_first_team_id']??(_teamABatting?widget.teamAId:widget.teamBId)).toString();
    final selected=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
      title:const Text('Match Settings'),
      content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(value:format,decoration:const InputDecoration(labelText:'Match Format'),
          items:const ['T6','T8','T10','T20','ODI','Test','Other'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setDialogState(()=>format=v??'Other')),
        TextField(controller:oversController,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Overs per innings')),
        TextField(controller:wicketsController,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'All Out Wickets')),
        const SizedBox(height:12),
        if(canCorrectToss)...[
          const Text('Toss Correction (no ball recorded yet)',style:TextStyle(fontWeight:FontWeight.bold)),
          DropdownButtonFormField<String>(value:tossWinner,decoration:const InputDecoration(labelText:'Toss Winner'),
            items:[DropdownMenuItem(value:widget.teamAId,child:Text(widget.teamAName)),DropdownMenuItem(value:widget.teamBId,child:Text(widget.teamBName))],onChanged:(v)=>setDialogState(()=>tossWinner=v??widget.teamAId)),
          DropdownButtonFormField<String>(value:tossDecision,decoration:const InputDecoration(labelText:'Toss Decision'),
            items:const [DropdownMenuItem(value:'bat',child:Text('Batting')),DropdownMenuItem(value:'bowl',child:Text('Bowling'))],onChanged:(v)=>setDialogState(()=>tossDecision=v??'bat')),
          DropdownButtonFormField<String>(value:battingFirst,decoration:const InputDecoration(labelText:'Manually Select Batting First'),
            items:[DropdownMenuItem(value:widget.teamAId,child:Text(widget.teamAName)),DropdownMenuItem(value:widget.teamBId,child:Text(widget.teamBName))],onChanged:(v)=>setDialogState(()=>battingFirst=v??widget.teamAId)),
        ]else const Text('Toss correction is unavailable because a ball has already been recorded.',style:TextStyle(color:Colors.grey)),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,null),child:const Text('Cancel')),FilledButton(onPressed:(){
        final overs=int.tryParse(oversController.text.trim());
        final wickets=int.tryParse(wicketsController.text.trim());
        if(overs==null||overs<1||wickets==null||wickets<1){ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Overs and wickets must be positive numbers.')));}
        else Navigator.pop(ctx,{'format':format,'overs':overs,'wickets':wickets,'tossWinner':tossWinner,'tossDecision':tossDecision,'battingFirst':battingFirst});
      },child:const Text('Save Settings'))],
    )));
    oversController.dispose();wicketsController.dispose();
    if(selected==null || !mounted)return;
    try{
      await _service.updateMatchSettings(widget.matchId,format:selected['format'].toString(),oversPerInnings:selected['overs'] as int,wicketsLimit:selected['wickets'] as int);
      if(canCorrectToss){
        await _service.updateTossCorrection(widget.matchId,tossWinnerTeamId:selected['tossWinner'].toString(),tossDecision:selected['tossDecision'].toString(),battingFirstTeamId:selected['battingFirst'].toString());
      }
      final newBattingFirst=selected['battingFirst'].toString()==widget.teamAId;
      final battingFirstChanged=canCorrectToss && newBattingFirst!=_teamABatting;
      setState((){
        _matchFormat=selected['format'].toString();_oversLimit=selected['overs'] as int;_wicketsLimit=selected['wickets'] as int;
        if(battingFirstChanged){
          _teamABatting=newBattingFirst;_striker.clear();_nonStriker.clear();_bowler.clear();
          _strikerPlayerId=null;_nonStrikerPlayerId=null;_bowlerPlayerId=null;_lineupReady=false;_replacementPending=false;
        }
      });
      if(battingFirstChanged)await _chooseOpeningLineup();
      _show('Match settings updated.',good:true);
    }catch(e){_show('Could not update match settings: $e');}
  }

  Future<void> _openMoreOptions() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF243B64),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => SafeArea(child: Wrap(children: [
        const Padding(padding: EdgeInsets.fromLTRB(20, 16, 20, 8), child: Center(child: Text('MORE SCORING OPTIONS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)))),
        ListTile(leading: const Icon(Icons.swap_horiz, color: Color(0xFFF2E9D8)), title: const Text('Swap strike', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'swap')),
        if (widget.superBallEnabled) ListTile(leading: const Icon(Icons.bolt, color: Color(0xFFF2E9D8)), title: const Text('Toggle Super Ball', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'superball')),
        ListTile(leading: const Icon(Icons.add_circle_outline, color: Color(0xFFF2E9D8)), title: const Text('Add Runs', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'add_runs')),
        ListTile(leading: const Icon(Icons.remove_circle_outline, color: Color(0xFFF2E9D8)), title: const Text('Penalty', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'penalty')),
        ListTile(leading: const Icon(Icons.person_off_outlined, color: Color(0xFFF2E9D8)), title: const Text('Retired Hurt', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'retired_hurt')),
        if (_innings == 2) ListTile(leading: const Icon(Icons.flag_outlined, color: Color(0xFFF2E9D8)), title: const Text('Change Target', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'target')),
        ListTile(leading: const Icon(Icons.settings, color: Color(0xFFF2E9D8)), title: const Text('Match Settings', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'settings')),
        ListTile(leading: const Icon(Icons.change_circle_outlined, color: Color(0xFFF2E9D8)), title: const Text('End Innings', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'innings')),
        ListTile(leading: const Icon(Icons.swap_horiz, color: Color(0xFFF2E9D8)), title: const Text('Change Innings / Batting Team', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'change_innings')),
        if (!_isSuperOver && _innings == widget.inningsPerTeam * 2) ListTile(leading: const Icon(Icons.bolt, color: Color(0xFFF2E9D8)), title: const Text('Start Super Over (if match tied)', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'start_super_over')),
        ListTile(leading: const Icon(Icons.block, color: Colors.red), title: const Text('Abandon Match', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'abandon')),
        ListTile(leading: const Icon(Icons.flag, color: Color(0xFFF2E9D8)), title: const Text('Finish Match', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context, 'finish')),
      ])));
    if (!mounted || choice == null) return;
    if (choice == 'swap') { final old = _striker.text; _striker.text = _nonStriker.text; _nonStriker.text = old; final oldId = _strikerPlayerId; _strikerPlayerId = _nonStrikerPlayerId; _nonStrikerPlayerId = oldId; setState(() {}); try{await _persistCurrentPlayers();}catch(e){_show('Could not save strike change: $e');} }
    else if (choice == 'superball') setState(() => _superBall = !_superBall);
    else if (choice == 'add_runs') await _manualAddRuns();
    else if (choice == 'penalty') await _manualPenalty();
    else if (choice == 'retired_hurt') await _retiredHurt();
    else if (choice == 'target') await _changeTarget();
    else if (choice == 'settings') await _openMatchSettings();
    else if (choice == 'innings') await _changeInnings();
    else if (choice == 'change_innings') await _changeInnings();
    else if (choice == 'start_super_over') await _startSuperOver();
    else if (choice == 'abandon') await _abandonMatch();
    else if (choice == 'finish') await _finishMatch();
  }

  void _openBallOptions() {
    setState(() {
      _showRunsWithBallMenu = true;
      _runsWithBallAdd = true;
      _showLegByeMenu = false;
      _showByeMenu = false;
      _showWideMenu = false;
    });
  }

  Future<void> _recordRunsWithBall(int amount) async {
    final add = _runsWithBallAdd;
    setState(() => _showRunsWithBallMenu = false);
    if (add) {
      await _record(extras: amount, extra: 'none', superBallDelivery: false,
        countsAsLegalBall: true, note: 'manual_ball_add:$amount');
    } else {
      await _record(penalty: amount, extra: 'none', superBallDelivery: false,
        countsAsLegalBall: true, note: 'manual_ball_minus:$amount');
    }
  }

  void _openRunsWithoutBallMenu() {
    setState(() {
      _showRunsWithoutBallMenu = true;
      _runsWithBallAdd = true;
      _showRunsWithBallMenu = false;
      _showLegByeMenu = false;
      _showByeMenu = false;
      _showWideMenu = false;
    });
  }

  Future<void> _recordRunsWithoutBall(int amount) async {
    final add = _runsWithBallAdd;
    setState(() => _showRunsWithoutBallMenu = false);
    await _record(
      runs: add ? amount : 0,
      penalty: add ? 0 : amount,
      extra: 'none',
      superBallDelivery: false,
      countsAsLegalBall: false,
      note: add ? 'manual_no_ball_add:$amount' : 'manual_no_ball_minus:$amount',
    );
  }

  Future<int?> _pickRuns(String title, String prompt, int min, int max) {
    return showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF395487),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: SizedBox(width: 340, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(prompt, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 18),
          Wrap(alignment: WrapAlignment.center, spacing: 14, runSpacing: 14,
            children: List<Widget>.generate(max - min + 1, (index) {
              final n = min + index;
              return SizedBox(width: 58, height: 58, child: ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, n),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF2E9D8), foregroundColor: Colors.black, shape: const CircleBorder(), padding: EdgeInsets.zero),
                child: Text('$n', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ));
            }),
          ),
        ])),
      ),
    );
  }


  Future<void> _recordHitBallTwice({required bool noBall}) async {
    final dismissedId = _strikerPlayerId;
    final dismissedName = _striker.text.trim();
    if (dismissedId == null || dismissedName.isEmpty || !_lineupReady || _busy) {
      _show('Select the striker before recording this OUT.');
      return;
    }
    setState(() {
      _showOutMenu = false;
      _showMoreOutMenu = false;
      _outSubmenuLabel = null;
    });
    await _record(
      wicket: true,
      wicketType: 'hit_ball_twice',
      superBallDelivery: false,
      dismissedBatterId: dismissedId,
      dismissedBatterName: dismissedName,
      extra: noBall ? 'no_ball' : 'none',
      extras: noBall ? 1 : 0,
      countsAsLegalBall: !noBall,
      allowAfterInningsLimit: true,
    );
    if (_events.isNotEmpty && _events.last['is_wicket'] == true &&
        _events.last['dismissed_batter_player_id']?.toString() == dismissedId &&
        _wickets < _maxWickets) {
      await _selectReplacementForDismissal(_events.last);
    }
  }

  Future<void> _recordHitWicket({required bool wide}) async {
    final dismissedId = _strikerPlayerId;
    final dismissedName = _striker.text.trim();
    if (dismissedId == null || dismissedName.isEmpty || !_lineupReady || _busy) {
      _show('Select the striker before recording this OUT.');
      return;
    }
    setState(() {
      _showOutMenu = false;
      _showMoreOutMenu = false;
      _outSubmenuLabel = null;
    });
    await _record(
      wicket: true,
      wicketType: 'hit_wicket',
      superBallDelivery: false,
      dismissedBatterId: dismissedId,
      dismissedBatterName: dismissedName,
      extra: wide ? 'wide' : 'none',
      extras: wide ? 1 : 0,
      countsAsLegalBall: !wide,
      allowAfterInningsLimit: true,
    );
    if (_events.isNotEmpty && _events.last['is_wicket'] == true &&
        _events.last['dismissed_batter_player_id']?.toString() == dismissedId &&
        _wickets < _maxWickets) {
      await _selectReplacementForDismissal(_events.last);
    }
  }

  Future<void> _recordStumpOut({required bool wide, required String fielderId}) async {
    if (_busy) return;
    final dismissedId = _strikerPlayerId;
    final dismissedName = _striker.text.trim();
    final fielding = _teamABatting ? _teamBSquad : _teamASquad;
    final matches = fielding.where((p) => p['id'].toString() == fielderId).toList();
    if (dismissedId == null || dismissedName.isEmpty || !_lineupReady) {
      _show('Select the striker before recording this OUT.');
      return;
    }
    if (matches.isEmpty) { _show('Select a valid fielder / wicketkeeper.'); return; }
    final keeper = matches.first;
    setState(() {
      _showOutMenu = false; _showMoreOutMenu = false; _outSubmenuLabel = null;
      _outFielderId = null; _stumpDeliveryChosen = false;
    });
    await _record(
      wicket: true, wicketType: 'stumped', superBallDelivery: false,
      dismissedBatterId: dismissedId, dismissedBatterName: dismissedName,
      wicketkeeperPlayerId: fielderId,
      wicketkeeperName: keeper['player_name']?.toString(),
      extra: wide ? 'wide' : 'none', extras: wide ? 1 : 0,
      countsAsLegalBall: !wide, allowAfterInningsLimit: true,
    );
    if (_events.isNotEmpty && _events.last['is_wicket'] == true &&
        _events.last['dismissed_batter_player_id']?.toString() == dismissedId &&
        _wickets < _maxWickets) {
      await _selectReplacementForDismissal(_events.last);
    }
  }

  Future<void> _handleOutOption(String label) async {
    final clean = label.replaceAll('\n', ' ').trim();
    if (clean == 'Hit Wicket') {
      final dismissedId = _strikerPlayerId;
      if (dismissedId == null || _striker.text.trim().isEmpty || !_lineupReady) {
        _show('Select the striker before recording this OUT.');
        return;
      }
      setState(() {
        _showOutMenu = true;
        _showMoreOutMenu = false;
        _outSubmenuLabel = 'Hit Wicket';
      });
      return;
    }
    if (clean == 'Stump') {
      if (_strikerPlayerId == null || _striker.text.trim().isEmpty || !_lineupReady) {
        _show('Select the striker before recording this OUT.');
        return;
      }
      setState(() {
        _showOutMenu = true; _showMoreOutMenu = false; _outSubmenuLabel = 'Stump';
        _outFielderId = null; _stumpDeliveryChosen = false; _outWideDelivery = false;
      });
      return;
    }
    if (clean == 'Run Out') {
      setState(() { _showOutMenu = false; _showMoreOutMenu = false; _outSubmenuLabel = null; });
      final details = await _runOutForm();
      if (details == null || !mounted) return;
      await _record(
        runs: details['runs'] as int? ?? 0,
        extra: details['extra']?.toString() ?? 'none',
        extras: details['extras'] as int? ?? 0,
        wicket: true, wicketType: 'run_out', superBallDelivery: false,
        dismissedBatterId: details['dismissedBatterId']?.toString(),
        dismissedBatterName: details['dismissedBatterName']?.toString(),
        fielderPlayerId: details['fielderPlayerId']?.toString(),
        fielderName: details['fielderName']?.toString(),
        fielder2PlayerId: details['fielder2PlayerId']?.toString(),
        fielder2Name: details['fielder2Name']?.toString(),
        note: details['note']?.toString(),
        countsAsLegalBall: details['countsAsLegalBall'] as bool?,
        allowAfterInningsLimit: true,
      );
      if (_events.isNotEmpty && _events.last['is_wicket'] == true && _wickets < _maxWickets) await _selectReplacementForDismissal(_events.last);
      return;
    }
    if (clean == 'Obstructing the Field') {
      setState(() { _showOutMenu = false; _showMoreOutMenu = false; _outSubmenuLabel = null; });
      final details = await _runOutForm(obstruction: true);
      if (details == null || !mounted) return;
      await _record(
        runs: details['runs'] as int? ?? 0,
        extra: details['extra']?.toString() ?? 'none',
        extras: details['extras'] as int? ?? 0,
        wicket: true, wicketType: 'obstructing_field', superBallDelivery: false,
        dismissedBatterId: details['dismissedBatterId']?.toString(),
        dismissedBatterName: details['dismissedBatterName']?.toString(),
        fielderPlayerId: details['fielderPlayerId']?.toString(),
        fielderName: details['fielderName']?.toString(),
        note: details['note']?.toString(),
        countsAsLegalBall: details['countsAsLegalBall'] as bool?,
        allowAfterInningsLimit: true,
      );
      if (_events.isNotEmpty && _events.last['is_wicket'] == true && _wickets < _maxWickets) await _selectReplacementForDismissal(_events.last);
      return;
    }
    final directDismissals = <String, String>{
      'Bowled': 'bowled',
      'LBW': 'lbw',
      'Over the Fence': 'over_the_fence',
    };
    if (directDismissals.containsKey(clean)) {
      final dismissedId = _strikerPlayerId;
      final dismissedName = _striker.text.trim();
      if (dismissedId == null || dismissedName.isEmpty || !_lineupReady) {
        _show('Select the striker before recording this OUT.');
        return;
      }
      setState(() {
        _showOutMenu = false;
        _showMoreOutMenu = false;
        _outSubmenuLabel = null;
      });
      await _record(
        wicket: true,
        wicketType: directDismissals[clean],
        superBallDelivery: false,
        dismissedBatterId: dismissedId,
        dismissedBatterName: dismissedName,
        countsAsLegalBall: true,
        allowAfterInningsLimit: true,
      );
      if (_events.isNotEmpty && _events.last['is_wicket'] == true &&
          _events.last['dismissed_batter_player_id']?.toString() == dismissedId &&
          _wickets < _maxWickets) {
        await _selectReplacementForDismissal(_events.last);
      }
      return;
    }
    final dismissal = switch (clean) {
      'Bowled' => 'bowled', 'Caught' => 'caught', 'Stump' => 'stumped',
      'Hit Wicket' => 'hit_wicket', 'LBW' => 'lbw',
      'Obstructing the Field' => 'obstructing_field', 'Mankad' => 'mankad',
      'Retired' => 'retired', 'Over the Fence' => 'over_the_fence',
      'One Hand One Bounce' => 'one_hand_one_bounce',
      'Hit the Ball Twice' => 'hit_ball_twice', 'Time Out' => 'timed_out',
      'Retired Hurt' => 'retired_hurt', _ => null,
    };
    if (dismissal == null) return;
    final batting = _teamABatting ? _teamASquad : _teamBSquad;
    final fielding = _teamABatting ? _teamBSquad : _teamASquad;
    if (dismissal == 'mankad') {
      if (_nonStrikerPlayerId == null || _nonStriker.text.trim().isEmpty || !_lineupReady) {
        _show('Select the non-striker before recording Mankad OUT.');
        return;
      }
      setState(() {
        _showOutMenu = true;
        _showMoreOutMenu = false;
        _outSubmenuLabel = 'Mankad';
        _outDismissedBatterId = _nonStrikerPlayerId;
        _outFielderId = null;
        _outWideDelivery = false;
      });
      return;
    }
    if (dismissal == 'retired_hurt') {
      setState(() {
        _showOutMenu = true; _outSubmenuLabel = clean;
        _outDismissedBatterId = _strikerPlayerId;
        _outFielderId = null; _outWideDelivery = false;
      });
      return;
    }
    setState(() {
      _showOutMenu = true; _showMoreOutMenu = false; _outSubmenuLabel = clean;
      _outDismissedBatterId = _strikerPlayerId;
      final requiresFielder = clean == 'Caught' || clean == 'One Hand One Bounce';
      _outFielderId = requiresFielder || fielding.isEmpty ? null : fielding.first['id'].toString();
      _outWideDelivery = false;
    });
  }

  Future<void> _recordMankadBySelectedFielder(String? fielderId) async {
    if (fielderId == null || _busy || !_lineupReady) return;
    final dismissedId = _nonStrikerPlayerId;
    final dismissedName = _nonStriker.text.trim();
    if (dismissedId == null || dismissedName.isEmpty) {
      _show('Select the non-striker before recording Mankad OUT.');
      return;
    }
    if (fielderId != _bowlerPlayerId || _bowler.text.trim().isEmpty) {
      _show('Select the current bowler.');
      return;
    }
    setState(() {
      _outSubmenuLabel = null;
      _showOutMenu = false;
      _showMoreOutMenu = false;
      _outDismissedBatterId = null;
      _outFielderId = null;
    });
    await _record(
      wicket: true,
      wicketType: 'mankad',
      superBallDelivery: false,
      dismissedBatterId: dismissedId,
      dismissedBatterName: dismissedName,
      fielderPlayerId: _bowlerPlayerId,
      fielderName: _bowler.text.trim(),
      countsAsLegalBall: false,
      allowAfterInningsLimit: true,
    );
    if (_events.isNotEmpty &&
        _events.last['is_wicket'] == true &&
        _events.last['dismissed_batter_player_id']?.toString() == dismissedId &&
        _wickets < _maxWickets) {
      await _selectReplacementForDismissal(_events.last);
    }
  }

  Future<void> _recordCaughtBySelectedFielder(String label, String? fielderId) async {
    if (fielderId == null || _busy) return;
    final dismissedId = _strikerPlayerId;
    final dismissedName = _striker.text.trim();
    if (dismissedId == null || dismissedName.isEmpty || !_lineupReady) {
      _show('Select the striker before recording this OUT.');
      return;
    }
    final fielding = _teamABatting ? _teamBSquad : _teamASquad;
    final matchingFielders = fielding.where((p) => p['id'].toString() == fielderId).toList();
    final fielder = matchingFielders.isEmpty ? null : matchingFielders.first;
    if (fielder == null) {
      _show('Select a valid fielder.');
      return;
    }
    final wicketType = label == 'Caught' ? 'caught' : 'one_hand_one_bounce';
    setState(() {
      _outSubmenuLabel = null;
      _showOutMenu = false;
      _showMoreOutMenu = false;
      _outDismissedBatterId = null;
      _outFielderId = null;
    });
    await _record(
      wicket: true,
      wicketType: wicketType,
      superBallDelivery: false,
      dismissedBatterId: dismissedId,
      dismissedBatterName: dismissedName,
      fielderPlayerId: fielderId,
      fielderName: fielder['player_name']?.toString(),
      countsAsLegalBall: true,
      allowAfterInningsLimit: true,
    );
    if (_events.isNotEmpty &&
        _events.last['is_wicket'] == true &&
        _events.last['dismissed_batter_player_id']?.toString() == dismissedId &&
        _wickets < _maxWickets) {
      await _selectReplacementForDismissal(_events.last);
    }
  }

  Future<void> _recordRetiredHurtForBatter(String batterId) async {
    if (_busy || !_lineupReady) return;
    final batting = _teamABatting ? _teamASquad : _teamBSquad;
    final batter = batting.firstWhere((p) => p['id'].toString() == batterId);
    setState(() {
      _showOutMenu = false;
      _showMoreOutMenu = false;
      _outSubmenuLabel = null;
      _outDismissedBatterId = null;
    });
    await _record(
      wicket: false,
      superBallDelivery: false,
      countsAsLegalBall: false,
      note: 'retired_hurt_batter',
      dismissedBatterId: batterId,
      dismissedBatterName: batter['player_name'].toString(),
      allowAfterInningsLimit: true,
    );
    if (_events.isNotEmpty && _events.last['note'] == 'retired_hurt_batter') {
      setState(() => _replacementPending = true);
      await _selectReplacementForDismissal(_events.last);
    }
  }

  Future<void> _recordRetiredOrTimedOutForBatter(String batterId, String dismissalLabel) async {
    if (_busy || !_lineupReady) return;
    final batting = _teamABatting ? _teamASquad : _teamBSquad;
    final matches = batting.where((p) => p['id'].toString() == batterId).toList();
    if (matches.isEmpty) return;
    final batter = matches.first;
    final isRetired = dismissalLabel == 'Retired';
    final note = isRetired ? 'retired_out' : 'timed_out';
    final wicketType = isRetired ? 'retired' : 'timed_out';
    setState(() {
      _showOutMenu = false;
      _showMoreOutMenu = false;
      _outSubmenuLabel = null;
      _outDismissedBatterId = null;
      _outFielderId = null;
    });
    await _record(
      wicket: true,
      wicketType: wicketType,
      superBallDelivery: false,
      countsAsLegalBall: false,
      note: note,
      dismissedBatterId: batterId,
      dismissedBatterName: batter['player_name'].toString(),
      allowAfterInningsLimit: true,
    );
    if (_events.isNotEmpty &&
        _events.last['is_wicket'] == true &&
        _events.last['dismissed_batter_player_id']?.toString() == batterId &&
        _wickets < _maxWickets) {
      await _selectReplacementForDismissal(_events.last);
    }
  }

  Future<void> _confirmOutSubmenu() async {
    final label = _outSubmenuLabel;
    if (label == null || _outDismissedBatterId == null || _busy) return;
    final clean = label.replaceAll('\n', ' ').trim();
    final dismissal = switch (clean) {
      'Bowled' => 'bowled', 'Caught' => 'caught', 'Stump' => 'stumped',
      'Hit Wicket' => 'hit_wicket', 'LBW' => 'lbw',
      'Obstructing the Field' => 'obstructing_field', 'Mankad' => 'mankad',
      'Retired' => 'retired', 'Over the Fence' => 'over_the_fence',
      'One Hand One Bounce' => 'one_hand_one_bounce',
      'Hit the Ball Twice' => 'hit_ball_twice', 'Time Out' => 'timed_out',
      _ => null,
    };
    final batting = _teamABatting ? _teamASquad : _teamBSquad;
    final fielding = _teamABatting ? _teamBSquad : _teamASquad;
    final batter = batting.firstWhere((p) => p['id'].toString() == _outDismissedBatterId);
    if (clean == 'Retired Hurt') {
      setState(() { _outSubmenuLabel = null; _showOutMenu = false; _showMoreOutMenu = false; });
      await _record(wicket: false, superBallDelivery: false, countsAsLegalBall: false,
        note: 'retired_hurt_batter', dismissedBatterId: _outDismissedBatterId,
        dismissedBatterName: batter['player_name'].toString(), allowAfterInningsLimit: true);
      if (_events.isNotEmpty && _events.last['note'] == 'retired_hurt_batter') {
        setState(() => _replacementPending = true);
        await _selectReplacementForDismissal(_events.last);
      }
      return;
    }
    if (dismissal == null) return;
    final fielder = _outFielderId == null ? null : fielding.firstWhere((p) => p['id'].toString() == _outFielderId);
    final needsFielder = dismissal == 'caught' || dismissal == 'one_hand_one_bounce' || dismissal == 'stumped';
    if (needsFielder && fielder == null) { _show('Select a fielder / wicketkeeper first.'); return; }
    final isWide = _outWideDelivery && (dismissal == 'stumped' || dismissal == 'hit_wicket');
    setState(() { _outSubmenuLabel = null; _showOutMenu = false; _showMoreOutMenu = false; });
    await _record(wicket: true, wicketType: dismissal, superBallDelivery: false,
      dismissedBatterId: _outDismissedBatterId, dismissedBatterName: batter['player_name'].toString(),
      fielderPlayerId: (dismissal == 'caught' || dismissal == 'one_hand_one_bounce') ? _outFielderId : null,
      fielderName: (dismissal == 'caught' || dismissal == 'one_hand_one_bounce') ? fielder == null ? null : fielder['player_name']?.toString() : null,
      wicketkeeperPlayerId: dismissal == 'stumped' ? _outFielderId : null,
      wicketkeeperName: dismissal == 'stumped' ? (fielder == null ? null : fielder['player_name']?.toString()) : null,
      extra: isWide ? 'wide' : 'none', extras: isWide ? 1 : 0,
      countsAsLegalBall: dismissal == 'mankad' || dismissal == 'retired' ? false : !isWide,
      note: dismissal == 'retired' ? 'retired_out' : null,
      allowAfterInningsLimit: true);
    if (_events.isNotEmpty && _events.last['is_wicket'] == true && _wickets < _maxWickets) await _selectReplacementForDismissal(_events.last);
  }

  Widget _outOptionButton(String label, {bool green = false}) {
    return SizedBox(
      width: double.infinity,
      height: 58,
      child: ElevatedButton(
        onPressed: _busy ? null : () => _handleOutOption(label),
        style: ElevatedButton.styleFrom(
          backgroundColor: green ? const Color(0xFF16A34A) : const Color(0xFFF3F4F6),
          foregroundColor: green ? Colors.white : const Color(0xFF111827),
          elevation: 2,
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }

  Widget _buildOutMenu({required bool more}) {
    final retiredHurtLabel = _outSubmenuLabel;
    if (retiredHurtLabel == 'Retired' || retiredHurtLabel == 'Time Out') {
      final strikerAvailable = _strikerPlayerId != null && _striker.text.trim().isNotEmpty;
      final nonStrikerAvailable = _nonStrikerPlayerId != null && _nonStriker.text.trim().isNotEmpty;
      final label = retiredHurtLabel!;
      return Container(
        height: 280, width: double.infinity,
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
        decoration: BoxDecoration(color: const Color(0xFF075A9E), borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          Row(children: [
            IconButton(
              tooltip: 'Close $label',
              onPressed: () => setState(() { _outSubmenuLabel = null; _showOutMenu = false; _showMoreOutMenu = false; }),
              icon: const Icon(Icons.arrow_back, color: Colors.white, size: 26),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
          ]),
          const Spacer(),
          Row(children: [
            Expanded(child: SizedBox(height: 58, child: ElevatedButton(
              onPressed: _busy || !strikerAvailable ? null : () => _recordRetiredOrTimedOutForBatter(_strikerPlayerId!, label),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF3F4F6), foregroundColor: Colors.black, shape: const StadiumBorder()),
              child: Text(strikerAvailable ? _striker.text : 'Striker', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ))),
            const SizedBox(width: 12),
            Expanded(child: SizedBox(height: 58, child: ElevatedButton(
              onPressed: _busy || !nonStrikerAvailable ? null : () => _recordRetiredOrTimedOutForBatter(_nonStrikerPlayerId!, label),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black, shape: const StadiumBorder()),
              child: Text(nonStrikerAvailable ? _nonStriker.text : 'Non-striker', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ))),
          ]),
          const Spacer(),
        ]),
      );
    }
    if (retiredHurtLabel == 'Retired Hurt') {
      final strikerAvailable = _strikerPlayerId != null && _striker.text.trim().isNotEmpty;
      final nonStrikerAvailable = _nonStrikerPlayerId != null && _nonStriker.text.trim().isNotEmpty;
      return Container(
        height: 280, width: double.infinity,
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
        decoration: BoxDecoration(color: const Color(0xFF075A9E), borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          Row(children: [
            IconButton(
              tooltip: 'Close Retired Hurt',
              onPressed: () => setState(() { _outSubmenuLabel = null; _showOutMenu = false; _showMoreOutMenu = false; }),
              icon: const Icon(Icons.arrow_back, color: Colors.white, size: 26),
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('Retired Hurt', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
          ]),
          const Padding(
            padding: EdgeInsets.only(top: 2, bottom: 16),
            child: Text('without Counting a ball', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ),
          const Align(alignment: Alignment.centerLeft, child: Text('Batsman', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: SizedBox(height: 58, child: ElevatedButton(
              onPressed: _busy || !strikerAvailable ? null : () => _recordRetiredHurtForBatter(_strikerPlayerId!),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF3F4F6), foregroundColor: Colors.black, shape: const StadiumBorder()),
              child: Text(strikerAvailable ? _striker.text : 'Striker', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ))),
            const SizedBox(width: 12),
            Expanded(child: SizedBox(height: 58, child: ElevatedButton(
              onPressed: _busy || !nonStrikerAvailable ? null : () => _recordRetiredHurtForBatter(_nonStrikerPlayerId!),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black, shape: const StadiumBorder()),
              child: Text(nonStrikerAvailable ? _nonStriker.text : 'Non-striker', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ))),
          ]),
        ]),
      );
    }

    final label = _outSubmenuLabel;
    if (label?.toLowerCase() == 'hit the ball twice') {
      return Container(
        height: 280, width: double.infinity,
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
        decoration: BoxDecoration(color: const Color(0xFF075A9E), borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          Row(children: [
            IconButton(
              tooltip: 'Close Hit The Ball Twice',
              onPressed: () => setState(() { _outSubmenuLabel = null; _showOutMenu = false; _showMoreOutMenu = false; }),
              icon: const Icon(Icons.close, color: Colors.white, size: 28),
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('Hit The Ball Twice', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
          ]),
          const Spacer(),
          Row(children: [
            Expanded(child: SizedBox(height: 72, child: ElevatedButton(
              onPressed: _busy ? null : () => _recordHitBallTwice(noBall: false),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF075A9E), foregroundColor: Colors.white,
                elevation: 3, side: const BorderSide(color: Colors.white, width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
              child: const Text('Legal Ball', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            ))),
            const SizedBox(width: 12),
            Expanded(child: SizedBox(height: 72, child: ElevatedButton(
              onPressed: _busy ? null : () => _recordHitBallTwice(noBall: true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.white,
                elevation: 3, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
              child: const Text('No Ball', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            ))),
          ]),
          const Spacer(),
        ]),
      );
    }
    if (label == 'Mankad') {
      final currentBowlerId = _bowlerPlayerId;
      final currentBowlerName = _bowler.text.trim();
      return Container(
        height: 280, width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
        decoration: BoxDecoration(color: const Color(0xFF075A9E), borderRadius: BorderRadius.circular(18)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Mankad', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 18),
            const Text('Bowler Name', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                currentBowlerName.isEmpty ? 'Bowler not selected' : currentBowlerName,
                style: const TextStyle(color: Color(0xFF111827), fontSize: 17),
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _busy || currentBowlerId == null || currentBowlerName.isEmpty
                    ? null
                    : () => _recordMankadBySelectedFielder(currentBowlerId),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Done', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      );
    }
    if (label == 'Hit Wicket') {
      return Container(
        height: 280,
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
        decoration: BoxDecoration(
          color: const Color(0xFF075A9E),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Close Hit Wicket',
                  onPressed: () => setState(() {
                    _outSubmenuLabel = null;
                    _showOutMenu = false;
                    _showMoreOutMenu = false;
                  }),
                  icon: const Icon(Icons.close, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Hit Wicket',
                    style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 72,
                    child: ElevatedButton(
                      onPressed: _busy ? null : () => _recordHitWicket(wide: false),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF075A9E),
                        foregroundColor: Colors.white,
                        elevation: 3,
                        side: const BorderSide(color: Colors.white, width: 1.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      child: const Text('Legal Ball', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 72,
                    child: ElevatedButton(
                      onPressed: _busy ? null : () => _recordHitWicket(wide: true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        foregroundColor: Colors.white,
                        elevation: 3,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      child: const Text('Wide Ball', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
          ],
        ),
      );
    }
    if (label == 'Stump') {
      final fielding = _teamABatting ? _teamBSquad : _teamASquad;
      final legalSelected = _stumpDeliveryChosen && !_outWideDelivery;
      final wideSelected = _stumpDeliveryChosen && _outWideDelivery;
      return Container(
        height: 280, width: double.infinity,
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
        decoration: BoxDecoration(color: const Color(0xFF075A9E), borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          Row(children: [
            IconButton(tooltip: 'Close Stump', onPressed: () => setState(() {
              _outSubmenuLabel = null; _showOutMenu = false; _showMoreOutMenu = false;
              _stumpDeliveryChosen = false;
            }), icon: const Icon(Icons.close, color: Colors.white, size: 28)),
            const SizedBox(width: 8),
            const Expanded(child: Text('Stump', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: SizedBox(height: 66, child: ElevatedButton(
              onPressed: _busy ? null : () => setState(() {
                _outWideDelivery = false; _stumpDeliveryChosen = true; _outFielderId = null;
              }),
              style: ElevatedButton.styleFrom(
                backgroundColor: legalSelected ? const Color(0xFF064477) : const Color(0xFFF3F4F6),
                foregroundColor: legalSelected ? Colors.white : const Color(0xFF075A9E),
                elevation: legalSelected ? 6 : 2,
                side: BorderSide(color: legalSelected ? const Color(0xFFF59E0B) : Colors.white, width: legalSelected ? 4 : 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('Legal Ball', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                if (legalSelected) const Text('✓ SELECTED', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
              ]),
            ))),
            const SizedBox(width: 12),
            Expanded(child: SizedBox(height: 66, child: ElevatedButton(
              onPressed: _busy ? null : () => setState(() {
                _outWideDelivery = true; _stumpDeliveryChosen = true; _outFielderId = null;
              }),
              style: ElevatedButton.styleFrom(
                backgroundColor: wideSelected ? const Color(0xFFD97706) : const Color(0xFFF3F4F6),
                foregroundColor: wideSelected ? Colors.white : const Color(0xFF075A9E),
                elevation: wideSelected ? 6 : 2,
                side: BorderSide(color: wideSelected ? Colors.white : const Color(0xFFF59E0B), width: wideSelected ? 4 : 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('Wide Ball', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                if (wideSelected) const Text('✓ SELECTED', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
              ]),
            ))),
          ]),
          const SizedBox(height: 12),
          const Align(alignment: Alignment.centerLeft, child: Text('Select Fielder / Wicket Keeper',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            value: fielding.any((p) => p['id'].toString() == _outFielderId) ? _outFielderId : null,
            hint: const Text('Select Fielder / Wicket Keeper'), dropdownColor: Colors.white,
            decoration: const InputDecoration(filled: true, fillColor: Colors.white,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4)),
            items: fielding.map((p) => DropdownMenuItem(value: p['id'].toString(),
              child: Text(p['player_name'].toString()))).toList(),
            onChanged: !_stumpDeliveryChosen || _busy ? null : (v) async {
              if (v == null) return;
              setState(() => _outFielderId = v);
              await _recordStumpOut(wide: _outWideDelivery, fielderId: v);
            },
          ),
        ]),
      );
    }
    if (label != null) {
      final clean = label.replaceAll('\n', ' ').trim();
      final batting = _teamABatting ? _teamASquad : _teamBSquad;
      final fielding = _teamABatting ? _teamBSquad : _teamASquad;
      final autoFielderDismissal = clean == 'Caught' || clean == 'One Hand One Bounce';
      final needsFielder = autoFielderDismissal || clean == 'Stump';
      final wideAllowed = clean == 'Stump' || clean == 'Hit Wicket';
      return Container(
        height: 280, width: double.infinity, padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        decoration: BoxDecoration(color: const Color(0xFF075A9E), borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          Row(children: [
            IconButton(onPressed: () => setState(() => _outSubmenuLabel = null), icon: const Icon(Icons.arrow_back, color: Colors.white)),
            Expanded(child: Text(clean, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold))),
          ]),
          if (!autoFielderDismissal) ...[
            const Align(alignment: Alignment.centerLeft, child: Text('Dismissed Batsman', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            const SizedBox(height: 4),
            Row(children: [
              for (final p in batting.where((p) => p['id'].toString() == _strikerPlayerId || p['id'].toString() == _nonStrikerPlayerId))
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ElevatedButton(
                  onPressed: () => setState(() => _outDismissedBatterId = p['id'].toString()),
                  style: ElevatedButton.styleFrom(backgroundColor: _outDismissedBatterId == p['id'].toString() ? const Color(0xFFF59E0B) : const Color(0xFFF3F4F6), foregroundColor: Colors.black),
                  child: Text(p['player_name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                ))),
            ]),
          ],
          if (needsFielder) ...[
            const SizedBox(height: 8),
            const Align(alignment: Alignment.centerLeft, child: Text('Select Fielder / Wicketkeeper', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            DropdownButtonFormField<String>(
              value: fielding.any((p) => p['id'].toString() == _outFielderId) ? _outFielderId : null,
              dropdownColor: Colors.white, decoration: const InputDecoration(filled: true, fillColor: Colors.white, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4)),
              items: fielding.map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text(p['player_name'].toString()))).toList(),
              onChanged: autoFielderDismissal
                  ? (v) async {
                      setState(() => _outFielderId = v);
                      if (v != null) await _recordCaughtBySelectedFielder(clean, v);
                    }
                  : (v) => setState(() => _outFielderId = v),
            ),
          ],
          if (wideAllowed) SwitchListTile(
            dense: true, contentPadding: EdgeInsets.zero, title: const Text('Wide delivery', style: TextStyle(color: Colors.white)),
            subtitle: const Text('Adds 1 wide extra; not a legal ball', style: TextStyle(color: Colors.white70)),
            value: _outWideDelivery, onChanged: (v) => setState(() => _outWideDelivery = v),
          ),
          const Spacer(),
          if (!autoFielderDismissal)
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => setState(() { _outSubmenuLabel = null; }), child: const Text('Back'))),
              const SizedBox(width: 10),
              Expanded(child: ElevatedButton(
                onPressed: _busy ? null : _confirmOutSubmenu,
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.white),
                child: Text(clean == 'Retired Hurt' ? 'Confirm Retired Hurt' : 'Confirm OUT'),
              )),
            ]),
        ]),
      );
    }
    const mainOptions = [
      'Bowled', 'Caught', 'Run Out', 'Stump',
      'Hit Wicket', 'LBW', 'Obstructing\nthe Field', 'Retired Hurt',
    ];
    const moreOptions = [
      'Mankad', 'Retired', 'Over the Fence',
      'One Hand\nOne Bounce', 'Hit the Ball Twice', 'Time Out',
    ];
    final options = more ? moreOptions : mainOptions;
    return Container(
      height: 280, width: double.infinity, padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      decoration: BoxDecoration(color: const Color(0xFF075A9E), borderRadius: BorderRadius.circular(18)),
      child: Column(children: [
        Row(children: [
          IconButton(tooltip: 'Close Out menu', onPressed: () => setState(() { _showOutMenu = false; _showMoreOutMenu = false; _outSubmenuLabel = null; }),
            icon: const Icon(Icons.close, color: Colors.white, size: 26)),
          Container(width: 1, height: 28, color: Colors.white54), const SizedBox(width: 12),
          Expanded(child: Text(more ? 'More (Out Options)' : 'Out (Wicket)', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
        ]),
        const SizedBox(height: 5),
        Expanded(child: GridView.count(
          crossAxisCount: more ? 3 : 4, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero,
          mainAxisSpacing: 7, crossAxisSpacing: 7, childAspectRatio: more ? 2.15 : 1.65,
          children: [for (final option in options) _outOptionButton(option, green: !more && option == 'Retired Hurt')],
        )),
        if (more) SizedBox(height: 38, child: OutlinedButton.icon(
          onPressed: () => setState(() => _showMoreOutMenu = false),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white, width: 1.5), shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 28)),
          icon: const Icon(Icons.arrow_back, size: 19), label: const Text('Back', style: TextStyle(fontWeight: FontWeight.bold)),
        )) else SizedBox(height: 42, width: 150, child: ElevatedButton(
          onPressed: () => setState(() => _showMoreOutMenu = true),
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.white, elevation: 2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
          child: const Text('More', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        )),
      ]),
    );
  }

  Widget _buildNoBallMenu() {
    const blue = Color(0xFF075A9E);
    const pale = Color(0xFFE8F0FE);

    Widget makeTile(String label, String type, {int? value, ValueChanged<int>? onChanged, bool boundary = false}) {
      return Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 2))]),
        child: Column(children: [
          if (boundary) Container(margin: const EdgeInsets.only(top: 2), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1), decoration: BoxDecoration(color: pale, borderRadius: BorderRadius.circular(8)), child: const Text('Boundary', style: TextStyle(color: blue, fontWeight: FontWeight.bold, fontSize: 11))),
          Expanded(child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _busy ? null : () async {
              setState(() => _showNoBallMenu = false);
              if (type == 'only') {
                await _record(extra: 'no_ball', extras: 1, note: 'nb_only', countsAsLegalBall: false);
              } else if (type == 'four' || type == 'six') {
                final runs = type == 'four' ? 4 : 6;
                await _record(runs: runs, extra: 'no_ball', extras: 1, boundary: true, note: 'boundary_$runs', countsAsLegalBall: false);
              } else if (type == 'bat') {
                final runs = value ?? 1;
                await _record(runs: runs, extra: 'no_ball', extras: 1, note: 'nb_bat:$runs', countsAsLegalBall: false);
              } else if (type == 'bye' || type == 'leg_bye') {
                final runs = value ?? 1;
                await _record(extra: type, extras: runs + 1, note: type == 'bye' ? 'nb_bye:$runs' : 'nb_leg_bye:$runs', countsAsLegalBall: false);
              }
            },
            child: Center(child: Padding(padding: const EdgeInsets.all(4), child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black, fontSize: 14, fontWeight: FontWeight.bold))))),
          )),
          if (value != null && onChanged != null)
            Padding(padding: const EdgeInsets.only(bottom: 5), child: PopupMenuButton<int>(
              tooltip: 'Select runs',
              onSelected: onChanged,
              itemBuilder: (_) => [for (int n = 1; n <= 9; n++) PopupMenuItem<int>(value: n, child: Text('$n'))],
              child: Container(height: 28, margin: const EdgeInsets.symmetric(horizontal: 7), padding: const EdgeInsets.symmetric(horizontal: 12), decoration: BoxDecoration(color: blue, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFF1685E8), width: 1.5)), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text('$value', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)), const SizedBox(width: 8), const Icon(Icons.arrow_drop_down, color: Colors.white)])),
            )),
        ]),
      );
    }

    return SizedBox(height: 280, child: Column(children: [
      Row(children: [
        IconButton(onPressed: () => setState(() => _showNoBallMenu = false), icon: const Icon(Icons.close, color: Colors.white, size: 26)),
        const SizedBox(width: 6),
        const Expanded(child: Text('No Ball', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold))),
        const Icon(Icons.sports_cricket, color: pale),
      ]),
      const SizedBox(height: 8),
      Expanded(child: GridView.count(
        crossAxisCount: 3, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero,
        mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 1.45,
        children: [
          makeTile('Only No Ball', 'only'),
          makeTile('No Ball + Four', 'four', boundary: true),
          makeTile('No Ball + Six', 'six', boundary: true),
          makeTile('NB + Score', 'bat', value: _noBallScoreRuns, onChanged: (v) => setState(() => _noBallScoreRuns = v)),
          makeTile('NB + Leg Bye', 'leg_bye', value: _noBallLegByeRuns, onChanged: (v) => setState(() => _noBallLegByeRuns = v)),
          makeTile('NB + Bye', 'bye', value: _noBallByeRuns, onChanged: (v) => setState(() => _noBallByeRuns = v)),
        ],
      )),
    ]));
  }

  Future<void> _extra(String type) async {
    if (type == 'no_ball') {
      setState(() {
        _showNoBallMenu = true;
        _showLegByeMenu = false; _showByeMenu = false; _showWideMenu = false;
        _showRunsWithBallMenu = false; _showRunsWithoutBallMenu = false;
      });
      return;
    }
    if (type == 'wide') {
      setState(() => _showWideMenu = true);
      return;
    }

    int scoreRuns = 1;
    int byeRuns = 1;
    int legByeRuns = 1;
    final selection = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          const royalBlue = Color(0xFF075A9E);
          const lightBlue = Color(0xFFE8F0FE);

          Widget optionButton(String label, String value, {String? accent}) {
            return SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, {'type': value}),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  elevation: 2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: label),
                      if (accent != null) TextSpan(
                        text: accent,
                        style: const TextStyle(color: Color(0xFF075A9E), fontWeight: FontWeight.w900),
                      ),
                    ]),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            );
          }

          Widget runSelector(String label, String value, int selected, ValueChanged<int?> onChanged) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 54,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(dialogContext, {'type': value, 'runs': selected}),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      elevation: 2,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: selected,
                  isExpanded: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFF1685E8), width: 2),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFF1685E8), width: 2),
                    ),
                  ),
                  items: [for (int n = 1; n <= 9; n++) DropdownMenuItem(value: n, child: Text('$n'))],
                  onChanged: onChanged,
                ),
              ],
            );
          }

          Widget tile(Widget child) => SizedBox(width: 205, child: child);

          return AlertDialog(
            backgroundColor: royalBlue,
            surfaceTintColor: royalBlue,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            titlePadding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
            contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
            title: Row(children: [
              IconButton(
                tooltip: 'Close No Ball',
                onPressed: () => Navigator.pop(dialogContext),
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
              ),
              const SizedBox(width: 4),
              const Expanded(child: Text('No Ball', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.bold))),
              const Icon(Icons.sports_cricket, color: lightBlue, size: 28),
            ]),
            content: SizedBox(
              width: 660,
              child: SingleChildScrollView(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 16,
                  children: [
                    tile(optionButton('Only No Ball', 'only')),
                    tile(Column(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 3),
                        decoration: BoxDecoration(color: lightBlue, borderRadius: BorderRadius.circular(10)),
                        child: const Text('Boundary', style: TextStyle(color: royalBlue, fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 4),
                      optionButton('No Ball + ', 'four', accent: 'Four'),
                    ])),
                    tile(Column(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 3),
                        decoration: BoxDecoration(color: lightBlue, borderRadius: BorderRadius.circular(10)),
                        child: const Text('Boundary', style: TextStyle(color: royalBlue, fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 4),
                      optionButton('No Ball + ', 'six', accent: 'Six'),
                    ])),
                    tile(runSelector('NB + Score', 'bat', scoreRuns, (v) => setDialogState(() => scoreRuns = v ?? 1))),
                    tile(runSelector('NB + Leg Bye', 'leg_bye', legByeRuns, (v) => setDialogState(() => legByeRuns = v ?? 1))),
                    tile(runSelector('NB + Bye', 'bye', byeRuns, (v) => setDialogState(() => byeRuns = v ?? 1))),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (selection == null || !mounted) return;

    final choice = selection['type']?.toString() ?? '';
    final runs = selection['runs'] as int? ?? 0;
    if (choice == 'only') {
      await _record(extra: 'no_ball', extras: 1, note: 'nb_only', countsAsLegalBall: false);
    } else if (choice == 'four' || choice == 'six') {
      final boundaryRuns = choice == 'four' ? 4 : 6;
      await _record(
        runs: boundaryRuns,
        extra: 'no_ball',
        extras: 1,
        boundary: true,
        note: 'boundary_$boundaryRuns',
        countsAsLegalBall: false,
      );
    } else if (choice == 'bat') {
      await _record(runs: runs, extra: 'no_ball', extras: 1,
        note: 'nb_bat:$runs', countsAsLegalBall: false);
    } else if (choice == 'bye' || choice == 'leg_bye') {
      await _record(
        extra: choice,
        extras: 1 + runs,
        note: choice == 'bye' ? 'nb_bye:$runs' : 'nb_leg_bye:$runs',
        countsAsLegalBall: false,
      );
    }
  }

  Future<void> _startSuperOver() async {
    if (_busy || _isSuperOver) return;
    final finalRegularInnings=widget.inningsPerTeam*2;
    if(_innings!=finalRegularInnings){_show('Complete all regular innings before starting a Super Over.');return;}
    final finalInningsEvents=await _service.getBallEvents(widget.matchId,finalRegularInnings,isSuperOver:false);
    final finalLegalBalls=finalInningsEvents.where((e)=>e['counts_as_legal_ball']==true).length;
    final finalWickets=finalInningsEvents.where((e)=>e['is_wicket']==true).length;
    if(!_currentInningsCompleted && finalLegalBalls<_effectiveOversLimit*6 && finalWickets<_maxWickets){_show('End the final regular innings first using End Innings, then start the Super Over.');return;}
    final regularInnings = widget.inningsPerTeam * 2;
    var teamARuns = 0;
    var teamBRuns = 0;
    final battedTeams = <String>{};
    String? lastRegularBattingTeamId;
    for (var n = 1; n <= regularInnings; n++) {
      final events = await _service.getBallEvents(widget.matchId, n,isSuperOver:false);
      if(events.isEmpty){_show('Regular innings $n has no recorded events. Complete the match innings before starting a Super Over.');return;}
      lastRegularBattingTeamId=events.first['batting_team_id']?.toString();
      for (final event in events) {
        final teamId = event['batting_team_id']?.toString();
        if (teamId != null) battedTeams.add(teamId);
        final runs = (event['batter_runs'] as int? ?? 0) +
            (event['extra_runs'] as int? ?? 0) -
            (event['penalty_runs'] as int? ?? 0);
        if (teamId == widget.teamAId) teamARuns += runs;
        if (teamId == widget.teamBId) teamBRuns += runs;
      }
    }
    if (!battedTeams.contains(widget.teamAId) || !battedTeams.contains(widget.teamBId)) {
      _show('Both teams must complete their regular innings before a Super Over.');
      return;
    }
    if (teamARuns != teamBRuns) {
      _show('Super Over is available only when the regular match is tied.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start Super Over?'),
        content: const Text('Regular match is tied. The team that batted second in the regular match bats first in this Super Over. Super Over stats and NRR are kept separate.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Start')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if(lastRegularBattingTeamId==null){
      final matchInfo=await _service.getMatch(widget.matchId);
      final firstId=matchInfo['batting_first_team_id']?.toString()??widget.teamAId;
      lastRegularBattingTeamId=firstId==widget.teamAId?widget.teamBId:widget.teamAId;
    }
    try{await _service.updateCurrentInnings(widget.matchId,5,true,superOverFirstBattingTeamId:lastRegularBattingTeamId,clearPlayers:true);}catch(e){_show('Could not start Super Over: $e');return;}
    setState(() {
      _isSuperOver = true;
      _innings = 5;
      _superOverFirstBattingTeamId=lastRegularBattingTeamId;
      _teamABatting = lastRegularBattingTeamId==widget.teamAId;
      _events = [];
      _superBall = false;
      _striker.clear();_nonStriker.clear();_bowler.clear();_strikerPlayerId=null;_nonStrikerPlayerId=null;_bowlerPlayerId=null;
      _lineupReady=false;_replacementPending=false;_lastRecordedEventId=null;
    });
    await _load();
    if(mounted && _events.isEmpty)await _chooseOpeningLineup();
  }

  Future<void> _finishMatch() async {
    if(_busy||!mounted)return;
    setState(()=>_busy=true);
    try{
      final regularInnings=widget.inningsPerTeam*2;
      final matchInfo=await _service.getMatch(widget.matchId);
      var teamARuns=0,teamBRuns=0;
      final battingTeams=<String>{};
      for(var n=1;n<=regularInnings;n++){
        final events=await _service.getBallEvents(widget.matchId,n,isSuperOver:false);
        for(final event in events){
          final teamId=event['batting_team_id']?.toString();
          if(teamId!=null&&teamId.isNotEmpty)battingTeams.add(teamId);
          final runs=(event['batter_runs'] as int? ??0)+(event['extra_runs'] as int? ??0)-(event['penalty_runs'] as int? ??0);
          if(teamId==widget.teamAId)teamARuns+=runs;if(teamId==widget.teamBId)teamBRuns+=runs;
        }
      }
      if(!battingTeams.contains(widget.teamAId)||!battingTeams.contains(widget.teamBId)){
        _show('Cannot finish match yet: both teams must have at least one recorded batting innings.');return;
      }

      if(_isSuperOver){
        final roundStart=5+((_innings-5)~/2)*2;
        if(_innings.isOdd){_show('Both innings of this Super Over round must be completed first.');return;}
        final first=await _service.getBallEvents(widget.matchId,roundStart,isSuperOver:true);
        final second=await _service.getBallEvents(widget.matchId,roundStart+1,isSuperOver:true);
        if(first.isEmpty||second.isEmpty){_show('Both teams must bat in this Super Over round before finishing.');return;}
        int score(List<Map<String,dynamic>> events)=>events.fold<int>(0,(sum,e)=>sum+(e['batter_runs'] as int? ??0)+(e['extra_runs'] as int? ??0)-(e['penalty_runs'] as int? ??0));
        final firstRuns=score(first),secondRuns=score(second);
        final secondLegal=second.where((e)=>e['counts_as_legal_ball']==true).length;
        final secondWickets=second.where((e)=>e['is_wicket']==true).length;
        final secondClosed=_currentInningsCompleted||secondLegal>=_effectiveOversLimit*6||secondWickets>=_maxWickets;
        if(secondRuns<=firstRuns&&!secondClosed){_show('End the second Super Over innings before finishing the match.');return;}
        if(firstRuns==secondRuns){_show('Super Over is tied. End the round and start the next Super Over round; the match cannot be finalized yet.');return;}
      }else{
        if(_innings<regularInnings){
          if(widget.inningsPerTeam==1&&_innings==2){
            final firstId=matchInfo['batting_first_team_id']?.toString()??widget.teamAId;
            final chasingId=firstId==widget.teamAId?widget.teamBId:widget.teamAId;
            final firstRuns=firstId==widget.teamAId?teamARuns:teamBRuns;
            final chasingRuns=chasingId==widget.teamAId?teamARuns:teamBRuns;
            final target=await _service.getTargetCorrection(widget.matchId,2)??(firstRuns+1);
            if(chasingRuns<target){
              final closed=_currentInningsCompleted||_legalBalls>=_effectiveOversLimit*6||_wickets>=_maxWickets;
              if(!closed){_show('Complete or end the second innings before finishing the match.');return;}
              if(chasingRuns==target-1){_show('Regular match is tied. Start the Super Over before finishing the match.');return;}
            }
          }else{
            _show('Complete all regular innings before finishing the match.');return;
          }
        }else{
          final closed=_currentInningsCompleted||_legalBalls>=_effectiveOversLimit*6||_wickets>=_maxWickets;
          if(widget.inningsPerTeam==1){
            final firstId=matchInfo['batting_first_team_id']?.toString()??widget.teamAId;
            final chasingId=firstId==widget.teamAId?widget.teamBId:widget.teamAId;
            final firstRuns=firstId==widget.teamAId?teamARuns:teamBRuns;
            final chasingRuns=chasingId==widget.teamAId?teamARuns:teamBRuns;
            final target=await _service.getTargetCorrection(widget.matchId,2)??(firstRuns+1);
            if(chasingRuns<target&&!closed){_show('Complete or end the final innings before finishing the match.');return;}
            if(chasingRuns==target-1){_show('Regular match is tied. Start the Super Over before finishing the match.');return;}
          }else{
            if(!closed){_show('Complete or end the final innings before finishing the match.');return;}
            if(teamARuns==teamBRuns){_show('Regular match is tied. Start the Super Over before finishing the match.');return;}
          }
        }
      }

      await _service.updateCurrentInnings(widget.matchId,_innings,_isSuperOver,inningsCompleted:true,superOverFirstBattingTeamId:_superOverFirstBattingTeamId);
      await _service.updateMatchStatus(widget.matchId,'completed');
      _show('Match marked as completed.');
      if(mounted)Navigator.pop(context);
    }catch(e){_show('Could not finish match: $e');}
    finally{if(mounted)setState(()=>_busy=false);}
  }


  Future<void> _changeInnings() async {
    if(_busy)return;
    final maxInnings=widget.inningsPerTeam*2;
    final inningsClosedByOvers=_legalBalls>=_effectiveOversLimit*6;
    final inningsClosedByWickets=_wickets>=_maxWickets;
    var currentClosed=_currentInningsCompleted||inningsClosedByOvers||inningsClosedByWickets;

    if(!_isSuperOver && _innings>=maxInnings){
      if(!currentClosed){
        final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:const Text('End final innings early?'),
          content:Text('This final innings has $_oversText overs and $_wickets wickets. End it now?'),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep scoring')),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('End innings'))],
        ));
        if(confirmed!=true||!mounted)return;
      }
      try{await _service.updateCurrentInnings(widget.matchId,_innings,false,inningsCompleted:true);}catch(e){_show('Could not save innings completion: $e');return;}
      if(!mounted)return;
      setState(()=>_currentInningsCompleted=true);
      _show('Final innings ended. Finish the match or start a Super Over if tied.');
      return;
    }

    if(_isSuperOver && !_innings.isOdd){
      if(!currentClosed){
        final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:const Text('End Super Over innings early?'),
          content:Text('This Super Over innings has $_oversText overs and $_wickets wickets. End it now?'),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep scoring')),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('End innings'))],
        ));
        if(confirmed!=true||!mounted)return;
        currentClosed=true;
      }
      final roundStart=_innings-1;
      final first=await _service.getBallEvents(widget.matchId,roundStart,isSuperOver:true);
      final second=await _service.getBallEvents(widget.matchId,_innings,isSuperOver:true);
      if(first.isEmpty||second.isEmpty){_show('Both Super Over innings must have recorded events before the round result can be checked.');return;}
      int roundRuns(List<Map<String,dynamic>> events)=>events.fold<int>(0,(sum,e)=>sum+(e['batter_runs'] as int? ?? 0)+(e['extra_runs'] as int? ?? 0)-(e['penalty_runs'] as int? ?? 0));
      if(roundRuns(first)!=roundRuns(second)){
        try{await _service.updateCurrentInnings(widget.matchId,_innings,true,inningsCompleted:true,superOverFirstBattingTeamId:_superOverFirstBattingTeamId);}catch(e){_show('Could not save Super Over completion: $e');return;}
        if(!mounted)return;
        setState(()=>_currentInningsCompleted=true);
        _show('Super Over winner decided. Finish the match to finalize the result.');
        return;
      }
    }

    if(!currentClosed){
      final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('End this innings early?'),
        content:Text('This innings has $_oversText overs and $_wickets wickets. The $_effectiveOversLimit-over limit has not been reached. Continue only if the innings is being ended early.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep scoring')),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('End innings'))],
      ));
      if(confirmed!=true||!mounted)return;
    }

    final nextInnings=_innings+1;
    final nextIsSuperOver=_isSuperOver;
    var nextTeamABatting=false;
    if(nextIsSuperOver){
      final firstTeamId=_superOverFirstBattingTeamId??widget.teamBId;
      final round=((nextInnings-5)~/2)+1;
      final firstTeamThisRound=round.isOdd?firstTeamId:(firstTeamId==widget.teamAId?widget.teamBId:widget.teamAId);
      nextTeamABatting=nextInnings.isOdd?firstTeamThisRound==widget.teamAId:firstTeamThisRound!=widget.teamAId;
    }else{
      nextTeamABatting=!_teamABatting;
    }
    try{
      await _service.updateCurrentInnings(widget.matchId,nextInnings,nextIsSuperOver,inningsCompleted:false,superOverFirstBattingTeamId:_superOverFirstBattingTeamId,clearPlayers:true);
    }catch(e){_show('Could not save innings change: $e');return;}
    if(!mounted)return;
    setState(() {
      _innings=nextInnings;_teamABatting=nextTeamABatting;_events=[];_superBall=false;_currentInningsCompleted=false;
      _striker.clear();_nonStriker.clear();_bowler.clear();_strikerPlayerId=null;_nonStrikerPlayerId=null;_bowlerPlayerId=null;
      _lineupReady=false;_replacementPending=false;_lastRecordedEventId=null;
    });
    await _load();
    if(mounted && _innings==2 && !_isSuperOver)await _refreshTarget();
    if(mounted && _events.isEmpty)await _chooseOpeningLineup();
  }

  @override
  void initState() {
    super.initState();
    // Super Ball rules may be enabled for the match, but apply only when the scorer toggles this ball on.
    _superBall = false;
    _teamABatting = widget.initialTeamABatting;
    _oversLimit = widget.oversLimit;
    _wicketsLimit = widget.wicketsLimit;
    _matchFormat = widget.matchFormat;
    _innings = widget.initialInnings;
    _isSuperOver = widget.initialIsSuperOver;
    _superOverFirstBattingTeamId=widget.superOverFirstBattingTeamId;
    _currentInningsCompleted=widget.initialInningsCompleted;
    _prepareLineup();
  }

  @override
  void dispose() {
    _striker.dispose();
    _nonStriker.dispose();
    _bowler.dispose();
    super.dispose();
  }

  @override
  Widget _buildFullScorecard() {
    final teamId = _scorecardTeamASelected ? widget.teamAId : widget.teamBId;
    final teamName = _scorecardTeamASelected ? widget.teamAName : widget.teamBName;
    final events = _scorecardEvents.where((e) => e['is_super_over'] != true && e['batting_team_id']?.toString() == teamId).toList();
    final batters=<String,Map<String,int>>{}, bowlers=<String,Map<String,int>>{};
    final dismissals=<String,String>{}, falls=<String>[];
    int total=0,extras=0,balls=0,wickets=0;
    for(final e in events){
      final name=(e['striker_name']??'Batter').toString(),bowler=(e['bowler_name']??'Bowler').toString();
      final runs=e['batter_runs'] as int? ?? 0,ex=e['extra_runs'] as int? ?? 0,type=(e['extra_type']??'none').toString(),note=(e['note']??'').toString();
      final noBallAdjustment=note.startsWith('manual_no_ball_');
      final b=batters.putIfAbsent(name,()=>{'r':0,'b':0,'4':0,'6':0});if(!noBallAdjustment)b['r']=b['r']!+runs;
      if(!noBallAdjustment&&!note.startsWith('retired_hurt_')&&note!='retired_out'&&note!='timed_out'&&type!='wide'&&e['wicket_type']!='retired'&&e['wicket_type']!='retired_out'){b['b']=b['b']!+1;}if(e['counts_as_legal_ball']==true)balls++;
      if(note=='boundary_4')b['4']=b['4']!+1;if(note=='boundary_6')b['6']=b['6']!+1;
      total+=runs+ex-(e['penalty_runs'] as int? ?? 0);extras+=ex;
      final bw=bowlers.putIfAbsent(bowler,()=>{'r':0,'b':0,'w':0});
      var conceded=noBallAdjustment?0:runs;if(note.startsWith('nb_bye:')||note.startsWith('nb_leg_bye:'))conceded++;else if(type!='bye'&&type!='leg_bye')conceded+=ex;
      bw['r']=bw['r']!+conceded;if(!noBallAdjustment&&e['counts_as_legal_ball']==true)bw['b']=bw['b']!+1;
      if(e['is_wicket']==true){wickets++;final out=(e['dismissed_batter_name']??name).toString();dismissals[out]=(e['wicket_type']??'out').toString().replaceAll('_',' ');falls.add(wickets.toString()+' '+out+' '+total.toString()+' ('+((e['over_number'] as int? ?? 0)+1).toString()+'.'+(e['ball_number']??0).toString()+')');if({'bowled','caught','lbw','stumped','hit_wicket'}.contains(e['wicket_type']))bw['w']=bw['w']!+1;}
    }
    Widget cell(String v,{bool bold=false,double width=35})=>SizedBox(width:width,child:Text(v,textAlign:TextAlign.center,style:TextStyle(fontWeight:bold?FontWeight.bold:FontWeight.normal)));
    return Column(children:[
      Row(children:[
        Expanded(child:InkWell(onTap:()=>setState(()=>_scorecardTeamASelected=true),child:Container(padding:const EdgeInsets.all(13),color:_scorecardTeamASelected?const Color(0xFF304B80):Colors.transparent,child:Text(widget.teamAName,textAlign:TextAlign.center,style:TextStyle(color:_scorecardTeamASelected?Colors.white:Colors.black,fontWeight:FontWeight.bold))))),
        Expanded(child:InkWell(onTap:()=>setState(()=>_scorecardTeamASelected=false),child:Container(padding:const EdgeInsets.all(13),color:!_scorecardTeamASelected?const Color(0xFF304B80):Colors.transparent,child:Text(widget.teamBName,textAlign:TextAlign.center,style:TextStyle(color:!_scorecardTeamASelected?Colors.white:Colors.black,fontWeight:FontWeight.bold))))),
      ]),
      if(events.isEmpty) const Padding(padding:EdgeInsets.all(20),child:Text('No scorecard available yet.')),
      if(events.isNotEmpty) Card(elevation:2,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:const BorderSide(color:Color(0xFFD7DDE8))),color:const Color(0xFFFFF4E2),child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
        Row(children:[const Expanded(child:Text('Batsman',style:TextStyle(color:Color(0xFF304B80),fontWeight:FontWeight.bold))),cell('R',bold:true),cell('B',bold:true),cell('4s',bold:true),cell('6s',bold:true),cell('SR',bold:true,width:48)]),
        for(final en in batters.entries) Column(children:[Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[Expanded(child:Text(en.key,style:const TextStyle(fontWeight:FontWeight.w600))),cell(en.value['r'].toString()),cell(en.value['b'].toString()),cell(en.value['4'].toString()),cell(en.value['6'].toString()),cell(en.value['b']==0?'0.0':(en.value['r']!*100/en.value['b']!).toStringAsFixed(1),width:48)])),if(dismissals.containsKey(en.key))Align(alignment:Alignment.centerLeft,child:Text(dismissals[en.key]!,style:const TextStyle(fontStyle:FontStyle.italic,color:Colors.black54)))]),
        const Divider(),
        Row(children:[const Expanded(child:Text('Extras',style:TextStyle(fontWeight:FontWeight.bold))),Text(extras.toString()),const Spacer(),const Text('Overs ',style:TextStyle(fontWeight:FontWeight.bold)),Text((balls~/6).toString()+'.'+(balls%6).toString())]),
        Row(children:[const Expanded(child:Text('Total',style:TextStyle(color:Color(0xFF304B80),fontWeight:FontWeight.bold))),Text(total.toString()+'/'+wickets.toString(),style:const TextStyle(color:Color(0xFF304B80),fontWeight:FontWeight.bold)),const Spacer(),const Text('Run Rate ',style:TextStyle(fontWeight:FontWeight.bold)),Text(balls==0?'0.0':(total*6/balls).toStringAsFixed(1))]),
        const SizedBox(height:15),
        Row(children:[const Expanded(child:Text('Bowler',style:TextStyle(color:Color(0xFF304B80),fontWeight:FontWeight.bold))),cell('O',bold:true),cell('M',bold:true),cell('R',bold:true),cell('W',bold:true),cell('Eco',bold:true,width:48)]),
        for(final en in bowlers.entries) Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[Expanded(child:Text(en.key)),cell((en.value['b']!~/6).toString()+'.'+(en.value['b']!%6).toString()),cell('0'),cell(en.value['r'].toString()),cell(en.value['w'].toString()),cell(en.value['b']==0?'0.0':(en.value['r']!*6/en.value['b']!).toStringAsFixed(1),width:48)])),
        if(falls.isNotEmpty)...[const SizedBox(height:15),const Align(alignment:Alignment.centerLeft,child:Text('Fall of Wickets',style:TextStyle(color:Color(0xFF304B80),fontWeight:FontWeight.bold))),for(final fall in falls)Align(alignment:Alignment.centerLeft,child:Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Text(fall)))],
      ]))),
    ]);
  }

  Widget build(BuildContext context) {
    final isInningsEnded = _currentInningsCompleted ||
        _legalBalls >= _effectiveOversLimit * 6 ||
        _wickets >= _maxWickets ||
        (_innings == 2 && !_isSuperOver && _targetRuns != null && _total >= _targetRuns!);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(title: const Text('Live Scoring'),
        backgroundColor: const Color(0xFF075A9E), foregroundColor: Colors.white),
      body: Column(children: [
        SizedBox(height: 48, child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(
          children: [
            for (final section in _scoringSections)
              InkWell(onTap: () => setState(() => _selectedScoringSection = section),
                child: Container(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _selectedScoringSection == section ? Colors.black : Colors.transparent, width: 2))),
                  child: Text(section, style: TextStyle(color: _selectedScoringSection == section ? Colors.black : Colors.grey.shade700, fontWeight: FontWeight.w600)))),
          ],
        ))),
        Expanded(child: LayoutBuilder(builder: (context, constraints) => SizedBox(width: constraints.maxWidth, child: SingleChildScrollView(child: Column(children: [
        if (_selectedScoringSection == 'Scoring') Column(children: [
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
            Text('${_isSuperOver ? 'Super Over' : '$_battingName ($_innings${_innings == 1 ? 'st' : _innings == 2 ? 'nd' : _innings == 3 ? 'rd' : 'th'} Innings)'}', style: const TextStyle(fontWeight: FontWeight.w500)),
            Text('$_total-$_wickets', style: const TextStyle(color: Color(0xFF075A9E), fontSize: 48, fontWeight: FontWeight.bold)),
          ])),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            Text('Extras - ${_events.fold<int>(0,(sum,e)=>sum+(e['extra_runs'] as int? ?? 0))}', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('Overs - $_oversText / $_effectiveOversLimit', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('CRR - ${_legalBalls == 0 ? '0.0' : (_total*6/_legalBalls).toStringAsFixed(1)}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
          if (_innings == 2 && !_isSuperOver && _targetRuns != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(children: [
            Text('Target - $_targetRuns    Req. RR - ${_legalBalls >= _effectiveOversLimit*6 ? '0.0' : ((_targetRuns! - _total).clamp(0, _targetRuns!) * 6 / (_effectiveOversLimit*6 - _legalBalls)).toStringAsFixed(1)}', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('Need ${(_targetRuns! - _total).clamp(0, _targetRuns!)} Runs off ${(_effectiveOversLimit*6 - _legalBalls).clamp(0, _effectiveOversLimit*6)}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ])),
          Card(color: const Color(0xFFF0F5F0), child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
            Text('Extras - ${_events.fold<int>(0, (sum, e) => sum + (e['extra_runs'] as int? ?? 0))}    Partnership - $_partnershipText    CRR - ${_legalBalls == 0 ? '0.0' : (_total * 6 / _legalBalls).toStringAsFixed(1)}', style: const TextStyle(fontWeight: FontWeight.bold), textAlign: TextAlign.center),
            const Divider(),
            Column(children: [
              Align(alignment: Alignment.centerRight, child: ElevatedButton(onPressed: _busy ? null : _swapStrike, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF9800), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap), child: const Text('Strike Change', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)))),
              const SizedBox(height: 4),
              Row(children: [
                const Expanded(flex: 3, child: Text('Batsman', style: TextStyle(fontWeight: FontWeight.bold))),
                for (final label in ['R', 'B', '4s', '6s']) Expanded(flex: 1, child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold))),
                const Expanded(flex: 2, child: Text('SR', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 7),
              for (final activeIdAndName in [(_strikerPlayerId, _striker.text), (_nonStrikerPlayerId, _nonStriker.text)]) if (activeIdAndName.$1 != null) Row(children: [
                Expanded(flex: 3, child: Row(children: [
                  if (activeIdAndName.$2.isEmpty)
                    OutlinedButton(
                      onPressed: _busy || !_replacementPending || _events.isEmpty ? null : () => _selectReplacementForDismissal(_events.last),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Select Batsman', style: TextStyle(fontSize: 12)),
                    )
                  else Flexible(child: Text('${activeIdAndName.$2 == _striker.text ? '${activeIdAndName.$2} *' : activeIdAndName.$2}', overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: activeIdAndName.$2 == _striker.text ? FontWeight.bold : FontWeight.normal, color: Colors.black, backgroundColor: activeIdAndName.$2 == _striker.text ? const Color(0xFFDCEEFF) : null))),
                  if (activeIdAndName.$2.isNotEmpty && _replacementBatterEditableId == activeIdAndName.$1) IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 22, minHeight: 22), icon: const Icon(Icons.edit, size: 14, color: Color(0xFF087F5B)), onPressed: _busy ? null : () => _changeReplacementBatter(activeIdAndName.$1!)),
                ])),
                for (final key in ['runs', 'balls', 'fours', 'sixes']) Expanded(flex: 1, child: Text((activeIdAndName.$2.isEmpty ? 0 : (_batterStats[activeIdAndName.$2]?[key] ?? 0)).toString(), textAlign: TextAlign.center)),
                Expanded(flex: 2, child: Text(activeIdAndName.$2.isEmpty || (_batterStats[activeIdAndName.$2]?['balls'] ?? 0) == 0 ? '0.0' : (((_batterStats[activeIdAndName.$2]?['runs'] ?? 0) * 100) / (_batterStats[activeIdAndName.$2]?['balls'] ?? 1)).toStringAsFixed(1), textAlign: TextAlign.center)),
              ]),
              const Divider(),
              Row(children: [
                const Expanded(flex: 3, child: Text('Bowler', style: TextStyle(fontWeight: FontWeight.bold))),
                for (final label in ['O', 'M', 'R', 'W']) Expanded(flex: 1, child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold))),
                const Expanded(flex: 2, child: Text('Eco', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 7),
              if (_bowler.text.isNotEmpty) InkWell(
                onTap: _canChangeBowlerBeforeFirstBall ? _changeBowlerBeforeFirstBall : null,
                child: Row(children: [
                  Expanded(flex: 3, child: Row(children: [
                    Flexible(child: Text(_bowler.text, overflow: TextOverflow.ellipsis)),
                    if (_canChangeBowlerBeforeFirstBall) const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Icon(Icons.edit, size: 14, color: Color(0xFF087F5B)),
                    ),
                  ])),
                  Expanded(flex: 1, child: Text('${(_bowlerStats[_bowler.text]?['balls'] ?? 0) ~/ 6}.${(_bowlerStats[_bowler.text]?['balls'] ?? 0) % 6}', textAlign: TextAlign.center)),
                  const Expanded(flex: 1, child: Text('0', textAlign: TextAlign.center)),
                  for (final key in ['runs', 'wickets']) Expanded(flex: 1, child: Text((_bowlerStats[_bowler.text]?[key] ?? 0).toString(), textAlign: TextAlign.center)),
                  Expanded(flex: 2, child: Text((_bowlerStats[_bowler.text]?['balls'] ?? 0) == 0 ? '0.0' : (((_bowlerStats[_bowler.text]?['runs'] ?? 0) * 6) / (_bowlerStats[_bowler.text]?['balls'] ?? 1)).toStringAsFixed(1), textAlign: TextAlign.center)),
                ]),
              ),
            ]),
          ]))),
        if (_selectedScoringSection == 'Scoring' && _events.isNotEmpty) Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFE4F2FF),
              border: Border.all(color: const Color(0xFF90CAF9)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SingleChildScrollView(
              controller: _ballStripScrollController,
              scrollDirection: Axis.horizontal,
              reverse: false,
              physics: const AlwaysScrollableScrollPhysics(),
              child: Row(
                children: [
                  for (var index = 0; index < _events.length; index++) ...[
                    if (!((_events[index]['note'] ?? '').toString().startsWith('manual_no_ball_')) && !((_events[index]['note'] ?? '').toString().startsWith('retired_hurt_')) && _events[index]['note'] != 'retired_out' && _events[index]['note'] != 'timed_out' && _events[index]['wicket_type'] != 'retired' && _events[index]['wicket_type'] != 'retired_out') ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Builder(builder: (context) {
                        final event = _events[index];
                        final extra = (event['extra_type'] ?? '').toString();
                        final isWicket = event['is_wicket'] == true;
                        final runs = event['batter_runs'] as int? ?? 0;
                        final extraRuns = event['extra_runs'] as int? ?? 0;
                        final note = (event['note'] ?? '').toString();
                        final isManualBallAdd = note.startsWith('manual_ball_add:');
                        final isManualBallMinus = note.startsWith('manual_ball_minus:');
                        final isNoBallBye = note.startsWith('nb_bye:');
                        final isNoBallLegBye = note.startsWith('nb_leg_bye:');
                        final isExtra = extra == 'wide' || extra == 'no_ball' || extra == 'leg_bye' || extra == 'bye';
                        final label = isWicket
                            ? 'W'
                            : isManualBallAdd ? '+${note.split(':').last}'
                            : isManualBallMinus ? '-${note.split(':').last}'
                            : extra == 'wide'
                                ? (note.startsWith('wide_additional:') ? 'WD${note.split(':').last}' : (extraRuns <= 1 ? 'WD' : 'WD${extraRuns - 1}'))
                                : extra == 'no_ball' || isNoBallLegBye || isNoBallBye
                                    ? 'NB${(runs + extraRuns - 1).clamp(0, 999)}'
                                            : extra == 'leg_bye'
                                                ? 'LB$extraRuns'
                                                : extra == 'bye'
                                                    ? 'B$extraRuns'
                                                    : runs == 0
                                                        ? '•'
                                                        : '$runs';
                        final color = isWicket
                            ? const Color(0xFFE53935)
                            : isManualBallAdd ? const Color(0xFF075A9E)
                            : isManualBallMinus ? const Color(0xFFD92332)
                            : isExtra
                                ? const Color(0xFFFFF4CC)
                                : runs >= 4
                                    ? const Color(0xFF075A9E)
                                    : const Color(0xFFD1D5DB);
                        return CircleAvatar(
                          radius: 17,
                          backgroundColor: color,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(label, style: TextStyle(
                              color: isWicket || isManualBallAdd || isManualBallMinus || (!isExtra && runs >= 4) ? Colors.white : Colors.black,
                              fontWeight: FontWeight.bold, fontSize: 12,
                            )),
                          ),
                        );
                      }),
                    ),
                    if (_events[index]['counts_as_legal_ball'] == true &&
                        _events.take(index + 1).where((e) => e['counts_as_legal_ball'] == true).length % 6 == 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Container(
                          width: 3, height: 30,
                          decoration: BoxDecoration(color: const Color(0xFFF59E0B), borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
        if (_selectedScoringSection == 'Scoring')
          SizedBox(
            width: double.infinity,
            child: Card(
              margin: EdgeInsets.zero,
              color: const Color(0xFF075A9E),
              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: isInningsEnded
                  ? SizedBox(
                      height: 280,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 280),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: double.infinity,
                                height: 52,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFF59E0B),
                                    foregroundColor: Colors.black,
                                    elevation: 2,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                  ),
                                  onPressed: _busy ? null : _changeInnings,
                                  child: const Text('End Innings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                ),
                              ),
                              const SizedBox(height: 18),
                              SizedBox(
                                width: double.infinity,
                                height: 52,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFF3F4F6),
                                    foregroundColor: const Color(0xFF075A9E),
                                    elevation: 2,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                  ),
                                  onPressed: _busy || _matchEventCount == 0 ? null : _undoLastBall,
                                  child: const Text('Undo', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : _showOutMenu
                  ? _buildOutMenu(more: _showMoreOutMenu)
                  : _showNoBallMenu
                  ? _buildNoBallMenu()
                  : (_showRunsWithBallMenu || _showRunsWithoutBallMenu || _showLegByeMenu || _showByeMenu || _showWideMenu)
                      ? ((_showRunsWithBallMenu || _showRunsWithoutBallMenu)
                          ? SizedBox(
                              height: 280,
                              child: Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2, bottom: 4),
                                    child: Row(children: [
                                      IconButton(
                                        tooltip: 'Close Runs With Ball',
                                        onPressed: () => setState(() { _showRunsWithBallMenu = false; _showRunsWithoutBallMenu = false; }),
                                        icon: const Icon(Icons.close, color: Colors.white, size: 28),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(_showRunsWithoutBallMenu ? 'Extra Runs Without Ball Count' : 'Extra Runs With Ball Count',
                                        maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold))),
                                    ]),
                                  ),
                                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    SizedBox(width: 132, height: 42, child: ElevatedButton(
                                      onPressed: () => setState(() => _runsWithBallAdd = true),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: _runsWithBallAdd ? const Color(0xFF2636C9) : const Color(0xFFF3F4F6),
                                        foregroundColor: _runsWithBallAdd ? Colors.white : const Color(0xFF2636C9),
                                        side: _runsWithBallAdd ? const BorderSide(color: Colors.white, width: 2) : BorderSide.none,
                                        shape: const StadiumBorder(), elevation: 2),
                                      child: const Text('ADD', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                    )),
                                    const SizedBox(width: 18),
                                    SizedBox(width: 132, height: 42, child: ElevatedButton(
                                      onPressed: () => setState(() => _runsWithBallAdd = false),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: !_runsWithBallAdd ? const Color(0xFFD92332) : const Color(0xFFF3F4F6),
                                        foregroundColor: !_runsWithBallAdd ? Colors.white : const Color(0xFFD92332),
                                        side: !_runsWithBallAdd ? const BorderSide(color: Colors.white, width: 2) : BorderSide.none,
                                        shape: const StadiumBorder(), elevation: 2),
                                      child: const Text('MINUS', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                    )),
                                  ]),
                                  const SizedBox(height: 10),
                                  Expanded(child: Center(child: SizedBox(width: 340, child: GridView.count(
                                    crossAxisCount: 5, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                                    mainAxisSpacing: 6, crossAxisSpacing: 8, childAspectRatio: 1,
                                    children: [for (int n = 1; n <= 9; n++)
                                      ElevatedButton(
                                        onPressed: _busy ? null : () => _showRunsWithoutBallMenu ? _recordRunsWithoutBall(n) : _recordRunsWithBall(n),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFFF3F4F6), foregroundColor: Colors.black,
                                          elevation: 3, padding: EdgeInsets.zero, shape: const CircleBorder()),
                                        child: Text('$n', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                                      )],
                                  )))),
                                ],
                              ),
                            )
                          : SizedBox(
                          height: 280,
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  IconButton(
                                    tooltip: _showWideMenu ? 'Close Wide' : (_showByeMenu ? 'Close Byes' : 'Close Leg Byes'),
                                    onPressed: () => setState(() { _showLegByeMenu = false; _showByeMenu = false; _showWideMenu = false; }),
                                    icon: const Icon(Icons.close, color: Colors.white, size: 28),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(_showWideMenu ? 'Wide' : (_showByeMenu ? 'Byes' : 'Leg Byes'), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                                ],
                              ),
                              if (_showWideMenu) ...[
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: 220,
                                  height: 48,
                                  child: ElevatedButton(
                                    onPressed: _busy ? null : () async {
                                      setState(() => _showWideMenu = false);
                                      await _record(extra: 'wide', extras: 1, note: 'wide_additional:0', countsAsLegalBall: false);
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFF3F4F6),
                                      foregroundColor: const Color(0xFF075A9E),
                                      elevation: 4,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                                    ),
                                    child: const Text('Only Wide', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ],
                              SizedBox(height: _showWideMenu ? 16 : 6),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: SizedBox(
                                    width: 300,
                                    child: GridView.count(
                                      crossAxisCount: 4,
                                      shrinkWrap: true,
                                      physics: const NeverScrollableScrollPhysics(),
                                      mainAxisSpacing: 10,
                                      crossAxisSpacing: 8,
                                      childAspectRatio: 1.18,
                                      children: [
                                        for (int n = 1; n <= 8; n++)
                                          ElevatedButton(
                                            onPressed: _busy ? null : () async {
                                              final extraType = _showWideMenu ? 'wide' : (_showByeMenu ? 'bye' : 'leg_bye');
                                              setState(() { _showLegByeMenu = false; _showByeMenu = false; _showWideMenu = false; });
                                              if (extraType == 'wide') {
                                                await _record(extra: 'wide', extras: n + 1, note: 'wide_additional:$n', countsAsLegalBall: false);
                                              } else {
                                                await _record(extra: extraType, extras: n);
                                              }
                                            },
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFFF3F4F6),
                                              foregroundColor: Colors.black,
                                              elevation: 4,
                                              shadowColor: Colors.black26,
                                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                            ),
                                            child: Text(_showWideMenu ? 'W +$n' : (_showByeMenu ? '$n-B' : '$n-LB'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ))
                      : Column(children: [
                const SizedBox(height: 4),
                if (!isInningsEnded) GridView.count(
                  crossAxisCount: 5,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: 1.18,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  children: [
                    for (final n in [1, 2, 3, 4, 6])
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF3F4F6),
                          foregroundColor: Colors.black,
                          elevation: 4,
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        onPressed: _busy ? null : () => _record(runs: n, boundary: n == 4 || n == 6),
                        child: FittedBox(fit: BoxFit.scaleDown, child: Text('$n',
                          maxLines: 1, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold))),
                      ),
                    for (final item in [('LB', 'leg_bye'), ('BYE', 'bye'), ('WIDE', 'wide'), ('NB', 'no_ball'), ('•', 'dot')])
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF3F4F6),
                          foregroundColor: Colors.black,
                          elevation: 1,
                          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        onPressed: _busy ? null : () {
                          if (item.$2 == 'wide' || item.$2 == 'no_ball') _extra(item.$2);
                          else if (item.$2 == 'bye' || item.$2 == 'leg_bye') _selectByeRuns(item.$2);
                          else _record(runs: 0, superBallDelivery: false);
                        },
                        child: FittedBox(fit: BoxFit.scaleDown, child: Text(item.$1,
                          maxLines: 1, softWrap: false, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
                      ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF3F4F6), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4), elevation: 4, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                      onPressed: _busy ? null : _openMoreOptions,
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.menu, size: 25), SizedBox(height: 2), Text('MORE', maxLines: 1, softWrap: false, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14))])),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF3F4F6), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4), elevation: 4, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                      onPressed: _busy ? null : _openBallOptions,
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('RUNS\nWith\nBall', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF3F4F6), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4), elevation: 4, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                      onPressed: _busy ? null : _openRunsWithoutBallMenu,
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('RUNS\nWithout\nBalls', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF3F4F6), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4), elevation: 4, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                      onPressed: _busy || _matchEventCount==0 ? null : _undoLastBall,
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.undo_rounded, size: 25), SizedBox(height: 2), Text('UNDO', maxLines: 1, softWrap: false, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14))])),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4), elevation: 4, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                      onPressed: _busy ? null : () => setState(() { _showOutMenu = true; _showMoreOutMenu = false; }),
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.delete_outline_rounded, size: 25), SizedBox(height: 2), Text('OUT', maxLines: 1, softWrap: false, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15))])),
                    ),
                  ],
                ),
                if (!isInningsEnded) const SizedBox(height: 12),
                if (!isInningsEnded) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  if (widget.outPenaltyEnabled)
                    Expanded(child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF3F4F6), foregroundColor: const Color(0xFFF59E0B), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14), shape: const StadiumBorder()),
                      onPressed: _busy ? null : _outWithPenalty,
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Out with Penalty', maxLines: 1, softWrap: false, style: TextStyle(fontSize: 15))),
                    )),
                  if (widget.outPenaltyEnabled && widget.superBallEnabled) const SizedBox(width: 10),
                  if (widget.superBallEnabled)
                    Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      const Flexible(child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('SUPER BALL', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12, decoration: TextDecoration.underline, decorationColor: Color(0xFFF59E0B), decorationThickness: 2)),
                        SizedBox(height: 3),
                        Text('Runs scored on this ball will be doubled', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 10)),
                      ])),
                      Switch(value: _superBall, onChanged: (v) => setState(() => _superBall = v), activeColor: const Color(0xFFF3F4F6)),
                    ])),
                ]),
            ]),
          ),
        ),
        ),
        const SizedBox(height: 8),
        ]),
      ]))))),
      ]),
    );
  }
}