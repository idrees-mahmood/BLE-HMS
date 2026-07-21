import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/bloc/patient_bloc.dart';
import 'package:hms_offline/features/patients/bloc/patient_event.dart';
import 'package:hms_offline/features/patients/bloc/patient_state.dart';
import 'package:hms_offline/features/patients/widgets/patient_card.dart';
import 'package:hms_offline/features/patients/widgets/patient_filter_bar.dart';

class PatientListScreen extends StatefulWidget {
  const PatientListScreen({super.key});

  @override
  State<PatientListScreen> createState() => _PatientListScreenState();
}

class _PatientListScreenState extends State<PatientListScreen> {
  @override
  void initState() {
    super.initState();
    context.read<PatientBloc>().add(const PatientLoadEvent());
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PatientBloc, PatientState>(
      listener: (context, state) {
        if (state is PatientError) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(state.message)));
        }
      },
      builder: (context, state) {
        final patients = state is PatientLoaded ? state.patients : <Patient>[];
        final wardFilter = state is PatientLoaded ? state.wardFilter : null;
        final query = state is PatientLoaded ? state.searchQuery : '';

        return Column(
          children: [
            PatientFilterBar(
              searchQuery: query,
              wardFilter: wardFilter,
              onSearch: (query) {
                context.read<PatientBloc>().add(PatientSearchEvent(query));
              },
              onWardFilter: (ward) {
                context.read<PatientBloc>().add(PatientFilterByWardEvent(ward));
              },
            ),
            Expanded(
              child: state is PatientLoading
                  ? const Center(child: CircularProgressIndicator())
                  : patients.isEmpty
                      ? const _EmptyState()
                      : RefreshIndicator(
                          onRefresh: () async {
                            context.read<PatientBloc>().add(const PatientLoadEvent());
                          },
                          child: ListView.builder(
                            itemCount: patients.length,
                            itemBuilder: (_, index) =>
                                PatientCard(patient: patients[index]),
                          ),
                        ),
            ),
          ],
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.people_outline, size: 64, color: Colors.grey),
          const SizedBox(height: 16),
          Text('No patients yet', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.person_add),
            label: const Text('Add your first patient'),
            onPressed: () => context.go('/patients/new'),
          ),
        ],
      ),
    );
  }
}