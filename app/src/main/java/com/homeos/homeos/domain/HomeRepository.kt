package com.homeos.homeos.domain

/** Defines local account, session, and module storage operations. */
interface HomeRepository {
    fun register(name: String, email: String, password: CharArray): Result<HomeUser>
    fun signIn(email: String, password: CharArray): Result<HomeUser>
    fun userById(id: Long): HomeUser?
    fun records(userId: Long, module: HomeModule): List<HomeRecord>
    fun saveRecord(userId: Long, record: HomeRecord)
    fun deleteRecord(userId: Long, recordId: Long)
    fun financeSummary(userId: Long): FinanceSummary
}
